#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  static constexpr const wchar_t kSingleInstanceMutexName[] =
      L"Local\\Shelf.Windows.SingleInstance";
  static constexpr const wchar_t kSingleInstancePropName[] =
      L"Shelf.SingleInstance.Hwnd";
  static constexpr const wchar_t kSingleInstanceActivateMessageName[] =
      L"Shelf.SingleInstance.Activate";

  // Returns the registered window message used to bring an existing Shelf
  // window to the foreground when a second instance launches.
  static UINT GetSingleInstanceActivateMessage();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Registered Win32 message ID for single-instance activation.
  UINT activate_message_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
