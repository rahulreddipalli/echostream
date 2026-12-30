/**
 * @file src/main.cpp
 * @brief Entry point for the native EchoStream Host engine.
 */
// standard includes
#include <codecvt>

// local includes
#include "echostream_host.h"
#include "confighttp.h"
#include "entry_handler.h"
#include "globals.h"
#include "httpcommon.h"
#include "input.h"
#include "logging.h"
#include "main.h"
#include "nvhttp.h"
#include "process.h"

#ifdef _WIN32
  #include "platform/windows/audio_install.h"
#endif

extern "C" {
#include "rswrapper.h"
}

using namespace std::literals;

std::map<std::string_view, std::function<int(const char *name, int argc, char **argv)>> cmd_to_func {
  {"creds"sv, [](const char *name, int argc, char **argv) {
     return args::creds(name, argc, argv);
   }},
  {"help"sv, [](const char *name, int argc, char **argv) {
     return args::help(name);
   }},
  {"version"sv, [](const char *name, int argc, char **argv) {
     return args::version();
   }},
#ifdef _WIN32
  {"managed-host"sv, [](const char *, int, char **) {
     // The desktop controller owns the catalog and managed streaming profile.
     const auto parent_pipe = GetStdHandle(STD_INPUT_HANDLE);
     if (GetFileType(parent_pipe) != FILE_TYPE_PIPE ||
         !std::filesystem::is_regular_file(config::sunshine.credentials_file)) {
       BOOST_LOG(error) << "EchoStream Host requires its local controller";
       return 1;
     }

     echostream_host::managed = true;
     if (http::init() || config::sunshine.username.empty()) {
       return 1;
     }

     // Initialize the existing streaming engine without the standalone host's
     // display recovery, NVIDIA profile changes, and other startup tweaks.
     task_pool.start(1);
     auto platform = platf::init();
     std::unique_ptr<platf::deinit_t> stream_input;
     if (platform) {
       reed_solomon_init();
       stream_input = input::init();
       echostream_host::streaming_available = static_cast<bool>(stream_input);
     }
     proc::refresh(config::stream.file_apps);
     auto shutdown = mail::man->event<bool>(mail::shutdown);
     std::thread gamestream {nvhttp::start};
     std::thread admin {confighttp::start};
     std::thread rtsp;
     if (echostream_host::streaming_available) {
       rtsp = std::thread {rtsp_stream::start};
     }
     auto discovery = platf::publish::start();
     auto next_game_exit_check = std::chrono::steady_clock::now();
     while (!shutdown->peek()) {
       DWORD buffered = 0;
       if (!PeekNamedPipe(parent_pipe, nullptr, 0, nullptr, &buffered, nullptr) || buffered > 0) {
         shutdown->raise(true);
         break;
       }
       if (std::chrono::steady_clock::now() >= next_game_exit_check) {
         nvhttp::reap_managed_virtual_game();
         next_game_exit_check = std::chrono::steady_clock::now() + 500ms;
       }
       std::this_thread::sleep_for(100ms);
     }

     discovery.reset();
     gamestream.join();
     admin.join();
     if (rtsp.joinable()) {
       rtsp.join();
       proc::proc.terminate();
     }
     task_pool.stop();
     task_pool.join();
     return lifetime::desired_exit_code.load();
   }},
#endif
};

int main(int argc, char *argv[]) {
  lifetime::argv = argv;

#ifdef _WIN32
  // Avoid searching the PATH in case a user has configured their system insecurely
  // by placing a user-writable directory in the system-wide PATH variable.
  SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);

  setlocale(LC_ALL, "C");
#endif

#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  // Use UTF-8 conversion for the default C++ locale (used by boost::log)
  std::locale utf8_locale(std::locale(), new std::codecvt_utf8<wchar_t>);
  std::locale::global(utf8_locale);
  boost::filesystem::path::imbue(utf8_locale);
#pragma GCC diagnostic pop

#ifdef _WIN32
  if (argc == 2 && std::string_view(argv[1]) == "--install-steam-streaming-speakers"sv) {
    return platf::install_steam_streaming_speakers();
  }
#endif

  mail::man = std::make_shared<safe::mail_raw_t>();

  // parse config file
  if (config::parse(argc, argv)) {
    return 0;
  }

  auto log_deinit_guard = logging::init(config::sunshine.min_log_level, config::sunshine.log_file);
  if (!log_deinit_guard) {
    BOOST_LOG(error) << "Logging failed to initialize"sv;
  }

  // logging can begin at this point
  // if anything is logged prior to this point, it will appear in stdout, but not in the log viewer in the UI
  // the version should be printed to the log before anything else
  BOOST_LOG(info) << PROJECT_NAME << " version: " << PROJECT_VERSION << " commit: " << PROJECT_VERSION_COMMIT;

  // Log publisher metadata
  log_publisher_data();

  // Log modified_config_settings
  for (auto &[name, val] : config::modified_config_settings) {
    BOOST_LOG(info) << "config: '"sv << name << "' = "sv << val;
  }
  config::modified_config_settings.clear();

  if (!config::sunshine.cmd.name.empty()) {
    auto fn = cmd_to_func.find(config::sunshine.cmd.name);
    if (fn == std::end(cmd_to_func)) {
      BOOST_LOG(fatal) << "Unknown command: "sv << config::sunshine.cmd.name;

      BOOST_LOG(info) << "Possible commands:"sv;
      for (auto &[key, _] : cmd_to_func) {
        BOOST_LOG(info) << '\t' << key;
      }

      return 7;
    }

    return fn->second(argv[0], config::sunshine.cmd.argc, config::sunshine.cmd.argv);
  }

  BOOST_LOG(error) << "Start the engine from EchoStream Host";
  return 1;
}
