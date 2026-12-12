#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

// Started by Windows at sign-in («--background»): FYONA lives in the tray and
// keeps delivering notifications without opening its window (owner 11-12).
bool g_start_hidden = false;

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // One FYONA per Windows session: a second launch brings the running one
  // (possibly hidden in the tray) to the front instead.
  HANDLE single = ::CreateMutexW(nullptr, TRUE, L"FyonaDesktopSingleInstance");
  if (single != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    // «Continue with Google» (owner 12-12): the browser comes back through
    // FYONA's own address and Windows starts FYONA with it. The running
    // FYONA is waiting for it (desktop_google_sign_in.dart reads this file
    // once and removes it); the one-time code in it is of no use to anyone
    // without the half that never left the running program.
    if (command_line != nullptr && ::wcsstr(command_line, L":/oauth2redirect") != nullptr) {
      wchar_t folder[MAX_PATH + 1] = {0};
      DWORD n = ::GetTempPathW(MAX_PATH, folder);
      if (n > 0 && n < MAX_PATH) {
        std::wstring path = std::wstring(folder) + L"fyona-google-return.txt";
        int bytes = ::WideCharToMultiByte(CP_UTF8, 0, command_line, -1, nullptr, 0, nullptr, nullptr);
        if (bytes > 1) {
          std::string text(static_cast<size_t>(bytes), '\0');
          ::WideCharToMultiByte(CP_UTF8, 0, command_line, -1, &text[0], bytes, nullptr, nullptr);
          HANDLE file = ::CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                                      FILE_ATTRIBUTE_NORMAL, nullptr);
          if (file != INVALID_HANDLE_VALUE) {
            DWORD written = 0;
            ::WriteFile(file, text.data(), static_cast<DWORD>(bytes - 1), &written, nullptr);
            ::CloseHandle(file);
          }
        }
      }
    }
    HWND running = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr);
    if (running != nullptr) {
      ::ShowWindow(running, SW_SHOW);
      ::ShowWindow(running, SW_RESTORE);
      ::SetForegroundWindow(running);
    }
    return EXIT_SUCCESS;
  }
  g_start_hidden = command_line != nullptr && ::wcsstr(command_line, L"--background") != nullptr;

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
  if (!window.Create(L"FYONA", origin, size)) {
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
