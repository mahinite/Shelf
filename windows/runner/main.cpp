#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

class ScopedHandle {
 public:
  explicit ScopedHandle(HANDLE handle) : handle_(handle) {}
  ~ScopedHandle() {
    if (handle_ != nullptr) {
      ::CloseHandle(handle_);
    }
  }

  ScopedHandle(const ScopedHandle&) = delete;
  ScopedHandle& operator=(const ScopedHandle&) = delete;

  HANDLE get() const { return handle_; }

 private:
  HANDLE handle_;
};

BOOL CALLBACK EnumShelfWindowProc(HWND hwnd, LPARAM lparam) {
  if (::GetPropW(hwnd, FlutterWindow::kSingleInstancePropName) != nullptr) {
    *reinterpret_cast<HWND*>(lparam) = hwnd;
    return FALSE;
  }
  return TRUE;
}

HWND FindExistingShelfWindow() {
  HWND existing = nullptr;
  ::EnumWindows(EnumShelfWindowProc, reinterpret_cast<LPARAM>(&existing));
  return existing;
}

void ActivateExistingShelfWindow() {
  constexpr int kMaxAttempts = 20;
  constexpr DWORD kRetryDelayMs = 100;

  HWND existing = nullptr;
  for (int attempt = 0; attempt < kMaxAttempts; ++attempt) {
    existing = FindExistingShelfWindow();
    if (existing != nullptr) {
      break;
    }
    ::Sleep(kRetryDelayMs);
  }
  if (existing == nullptr) {
    return;
  }

  DWORD existing_pid = 0;
  ::GetWindowThreadProcessId(existing, &existing_pid);
  if (existing_pid != 0) {
    ::AllowSetForegroundWindow(existing_pid);
  }

  const UINT activate_message =
      FlutterWindow::GetSingleInstanceActivateMessage();
  if (activate_message != 0) {
    ::PostMessageW(existing, activate_message, 0, 0);
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Enforce one Shelf process per Windows user session so multiple launches
  // cannot race on SharedPreferences session/window state or PDF cache files.
  ScopedHandle single_instance_mutex(
      ::CreateMutexW(nullptr, FALSE, FlutterWindow::kSingleInstanceMutexName));
  const DWORD mutex_error = ::GetLastError();
  if ((!single_instance_mutex.get() && mutex_error == ERROR_ACCESS_DENIED) ||
      (single_instance_mutex.get() && mutex_error == ERROR_ALREADY_EXISTS)) {
    ActivateExistingShelfWindow();
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Shelf", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
