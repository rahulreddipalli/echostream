/**
 * @file src/platform/windows/echo_game.h
 * @brief Tracks a game started by the managed host for graceful shutdown.
 */
#pragma once

#include <windows.h>
#pragma push_macro("uuid_t")
#include <dwmapi.h>
#pragma pop_macro("uuid_t")

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <memory>
#include <string>
#include <vector>

#include "src/echostream_host.h"

namespace echostream_host {
  namespace fs = std::filesystem;

  inline bool steam_running(const std::string &app_id) {
    if (app_id.empty() || app_id.find_first_not_of("0123456789") != std::string::npos) {
      return false;
    }
    const auto key = std::wstring {L"Software\\Valve\\Steam\\Apps\\"} +
      std::wstring {app_id.begin(), app_id.end()};
    DWORD running = 0;
    DWORD size = sizeof(running);
    return RegGetValueW(HKEY_CURRENT_USER, key.c_str(), L"Running", RRF_RT_REG_DWORD,
                        nullptr, &running, &size) == ERROR_SUCCESS && running != 0;
  }

  struct close_handle {
    void operator()(HANDLE handle) const { CloseHandle(handle); }
  };
  using handle_t = std::unique_ptr<void, close_handle>;

  class game_launch {
  public:
    game_launch(std::string uuid, std::string steam_id, const std::string &install_dir,
                const std::string &executable):
        uuid {std::move(uuid)},
        steam_id {std::move(steam_id)},
        preexisting_steam_game {steam_running(this->steam_id)},
        use_executable {!executable.empty()} {
      GetSystemTimeAsFileTime(&launched_at);
      const auto folder = fs::u8path(install_dir);
      std::error_code ec;
      if (folder.is_absolute() && folder != folder.root_path()) {
        directory = fs::canonical(folder, ec);
      }
      if (use_executable) {
        direct_executable = fs::canonical(fs::u8path(executable), ec);
      }
    }

    std::string uuid;
    bool close_requested = false;

    bool ready() {
      const auto window = (use_executable || steam_running(steam_id)) ? select_window() : nullptr;
      if (!window) {
        ready_window = nullptr;
        return false;
      }
      const auto now = std::chrono::steady_clock::now();
      if (window != ready_window) {
        ready_window = window;
        visible_since = now;
      }
      // Give the selected game window time to render after Steam starts it
      // or a splash screen hands off. The client also waits for decoded video.
      return now - visible_since >= std::chrono::milliseconds {550};
    }

    window_target capture_target() {
      if (!ready()) {
        return {};
      }
      DWORD process = 0;
      GetWindowThreadProcessId(ready_window, &process);
      if (!process) {
        return {};
      }
      return {reinterpret_cast<std::uintptr_t>(ready_window), process};
    }

    bool request_close() {
      if (!preexisting_steam_game) {
        refresh_windows(true);
      }
      close_requested = !preexisting_steam_game && observed_window;
      return close_requested;
    }

    bool exited() const {
      return !steam_running(steam_id) &&
        std::all_of(processes.begin(), processes.end(), [](const auto &process) {
          return WaitForSingleObject(process.handle.get(), 0) == WAIT_OBJECT_0;
        });
    }

    bool finished() const {
      return observed_window && exited();
    }

    bool startup_expired() const {
      return !observed_window &&
        std::chrono::steady_clock::now() - started >= std::chrono::minutes {2};
    }

  private:
    const std::chrono::steady_clock::time_point started = std::chrono::steady_clock::now();

    struct process_t {
      DWORD pid;
      handle_t handle;
    };

    static bool same_component(const fs::path &left, const fs::path &right) {
      return _wcsicmp(left.c_str(), right.c_str()) == 0;
    }

    bool matches_game(const fs::path &path) const {
      if (directory.empty()) {
        return false;
      }
      const auto mismatch = std::mismatch(directory.begin(), directory.end(),
                                          path.begin(), path.end(), same_component);
      if (mismatch.first != directory.end() || mismatch.second == path.end()) {
        return false;
      }
      // A direct launcher can hand off to Steam. Once Steam reports the title
      // running, also recognize its game windows inside this install directory.
      return !use_executable || steam_running(steam_id) ||
             same_component(path, direct_executable);
    }

    bool handle_window(HWND window, bool close) {
      if (!IsWindowVisible(window) || GetWindow(window, GW_OWNER) != nullptr) {
        return false;
      }
      DWORD pid = 0;
      GetWindowThreadProcessId(window, &pid);
      DWORD host_session = 0, session = 0;
      if (!pid || !ProcessIdToSessionId(GetCurrentProcessId(), &host_session) ||
          !ProcessIdToSessionId(pid, &session) || host_session != session) {
        return false;
      }

      handle_t handle {OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid)};
      FILETIME created {}, exited {}, kernel {}, user {};
      std::wstring image(32768, L'\0');
      DWORD size = static_cast<DWORD>(image.size());
      if (!handle || !GetProcessTimes(handle.get(), &created, &exited, &kernel, &user) ||
          ((close || !preexisting_steam_game) && CompareFileTime(&created, &launched_at) < 0) ||
          !QueryFullProcessImageNameW(handle.get(), 0, image.data(), &size)) {
        return false;
      }
      image.resize(size);
      std::error_code ec;
      const auto canonical_image = fs::canonical(fs::path {image}, ec);
      if (ec || !matches_game(canonical_image)) {
        return false;
      }
      DWORD owner = 0;
      GetWindowThreadProcessId(window, &owner);
      if (owner != pid || WaitForSingleObject(handle.get(), 0) != WAIT_TIMEOUT) {
        return false;
      }
      if (close) {
        PostMessageW(window, WM_CLOSE, 0, 0);
      }
      const auto already_tracked = std::any_of(processes.begin(), processes.end(),
        [pid](const auto &process) {
          return process.pid == pid && WaitForSingleObject(process.handle.get(), 0) == WAIT_TIMEOUT;
        });
      if (!already_tracked) {
        processes.push_back({pid, std::move(handle)});
      }
      observed_window = true;
      return true;
    }

    static std::uint64_t window_area(HWND window) {
      RECT client {};
      DWORD cloaked = 0;
      if (!IsWindowVisible(window) || IsIconic(window) ||
          GetWindow(window, GW_OWNER) != nullptr ||
          (GetWindowLongPtrW(window, GWL_EXSTYLE) & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) ||
          !GetClientRect(window, &client) || client.right <= 0 || client.bottom <= 0 ||
          (SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked)) {
        return 0;
      }
      return static_cast<std::uint64_t>(client.right) * client.bottom;
    }

    HWND select_window() {
      struct scan_t {
        game_launch &game;
        HWND foreground;
        HWND selected = nullptr;
        std::uint64_t area = 0;
      } scan {*this, GetForegroundWindow()};
      EnumWindows([](HWND window, LPARAM data) -> BOOL {
        auto &scan = *reinterpret_cast<scan_t *>(data);
        const auto area = window_area(window);
        const bool preferred = window == scan.foreground ||
          (window == scan.game.ready_window && scan.selected != scan.foreground);
        if (area && (area > scan.area || (area == scan.area && preferred)) &&
            scan.game.handle_window(window, false)) {
          scan.selected = window;
          scan.area = area;
        }
        return TRUE;
      }, reinterpret_cast<LPARAM>(&scan));
      return scan.selected;
    }

    bool refresh_windows(bool close) {
      struct scan_t {
        game_launch &game;
        bool close;
        bool found = false;
      } scan {*this, close};
      EnumWindows([](HWND window, LPARAM data) -> BOOL {
        auto &scan = *reinterpret_cast<scan_t *>(data);
        scan.found |= scan.game.handle_window(window, scan.close);
        return TRUE;
      }, reinterpret_cast<LPARAM>(&scan));
      return scan.found;
    }

    std::string steam_id;
    bool preexisting_steam_game;
    bool use_executable;
    bool observed_window = false;
    FILETIME launched_at {};
    HWND ready_window = nullptr;
    std::chrono::steady_clock::time_point visible_since;
    fs::path directory, direct_executable;
    std::vector<process_t> processes;
  };
}
