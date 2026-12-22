#include "flutter_window.h"

#include <optional>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kAccentChanged = WM_APP + 1;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterSystemTheme();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  theme_changed_.revoke();
  theme_settings_ = nullptr;
  theme_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

flutter::EncodableValue FlutterWindow::ReadAccent() const {
  if (theme_settings_) {
    try {
      using winrt::Windows::UI::ViewManagement::UIColorType;
      const auto accent = theme_settings_.GetColorValue(UIColorType::Accent);
      const int64_t argb = (int64_t{accent.A} << 24) |
                           (int64_t{accent.R} << 16) |
                           (int64_t{accent.G} << 8) | accent.B;
      return flutter::EncodableValue(argb);
    } catch (const winrt::hresult_error&) {
      // Dart retains its fallback palette if the system color is unavailable.
    }
  }
  return flutter::EncodableValue();
}

void FlutterWindow::RegisterSystemTheme() {
  theme_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "tup/system_theme",
          &flutter::StandardMethodCodec::GetInstance());
  theme_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "getAccent") {
      result->Success(ReadAccent());
    } else {
      result->NotImplemented();
    }
  });
  try {
    theme_settings_ = winrt::Windows::UI::ViewManagement::UISettings();
    theme_changed_ = theme_settings_.ColorValuesChanged(
        winrt::auto_revoke, [hwnd = GetHandle()](const auto&, const auto&) {
          PostMessage(hwnd, kAccentChanged, 0, 0);
        });
  } catch (const winrt::hresult_error&) {
    // The channel can still respond if Windows cannot register the event.
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case kAccentChanged:
      if (theme_channel_) {
        theme_channel_->InvokeMethod(
            "accentChanged",
            std::make_unique<flutter::EncodableValue>(ReadAccent()));
      }
      return 0;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
