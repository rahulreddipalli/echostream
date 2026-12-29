#pragma once

#include <windows.h>
#include <xinput.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <array>
#include <memory>
#include <string>

class EchostreamController {
 public:
  static constexpr UINT_PTR kPollTimer = 0x4543;

  explicit EchostreamController(flutter::BinaryMessenger* messenger)
      : channel_(messenger, "echostream/controller",
                 &flutter::StandardMethodCodec::GetInstance()) {}

  void Poll(HWND hwnd) {
    if (GetForegroundWindow() != hwnd) {
      if (active_) channel_.InvokeMethod("reset", nullptr);
      active_ = false;
      previous_.fill(0);
      return;
    }
    active_ = true;
    for (DWORD id = 0; id < static_cast<DWORD>(XUSER_MAX_COUNT); ++id) {
      XINPUT_STATE state{};
      const bool connected = XInputGetState(id, &state) == ERROR_SUCCESS;
      const unsigned before = previous_[id];
      unsigned after = connected ? Mask(state.Gamepad, before) : 0;
      if (after == before) continue;
      for (size_t i = 0; i < kButtons.size(); ++i) {
        const unsigned bit = 1u << i;
        if ((after & bit) == (before & bit)) continue;
        flutter::EncodableMap event{
          {flutter::EncodableValue("source"), flutter::EncodableValue(std::to_string(id))},
          {flutter::EncodableValue("button"), flutter::EncodableValue(kButtons[i])},
          {flutter::EncodableValue("down"), flutter::EncodableValue((after & bit) != 0)},
        };
        channel_.InvokeMethod("button", std::make_unique<flutter::EncodableValue>(event));
      }
      previous_[id] = after;
    }
  }

 private:
  static constexpr std::array<const char*, 13> kButtons{
    "up", "down", "left", "right", "a", "b", "x", "y",
    "lb", "rb", "lt", "rt", "menu",
  };

  static unsigned Mask(const XINPUT_GAMEPAD& pad, unsigned previous) {
    const WORD keys[] = {XINPUT_GAMEPAD_DPAD_UP, XINPUT_GAMEPAD_DPAD_DOWN,
      XINPUT_GAMEPAD_DPAD_LEFT, XINPUT_GAMEPAD_DPAD_RIGHT, XINPUT_GAMEPAD_A,
      XINPUT_GAMEPAD_B, XINPUT_GAMEPAD_X, XINPUT_GAMEPAD_Y,
      XINPUT_GAMEPAD_LEFT_SHOULDER, XINPUT_GAMEPAD_RIGHT_SHOULDER};
    unsigned value = 0;
    for (unsigned i = 0; i < 10; ++i) {
      if (pad.wButtons & keys[i]) value |= 1u << i;
    }
    if ((value & 15u) == 0) {
      const int x = pad.sThumbLX, y = pad.sThumbLY;
      const int ax = x < 0 ? -x : x, ay = y < 0 ? -y : y;
      const unsigned direction = ax > ay ? (x < 0 ? 4u : 8u) : (y < 0 ? 2u : 1u);
      if ((ax > ay ? ax : ay) >= ((previous & direction) ? 11468 : 18350)) value |= direction;
    }
    if (pad.bLeftTrigger >= ((previous & (1u << 10)) ? 80 : 140)) value |= 1u << 10;
    if (pad.bRightTrigger >= ((previous & (1u << 11)) ? 80 : 140)) value |= 1u << 11;
    if (pad.wButtons & XINPUT_GAMEPAD_START) value |= 1u << 12;
    return value;
  }

  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::array<unsigned, XUSER_MAX_COUNT> previous_{};
  bool active_ = false;
};
