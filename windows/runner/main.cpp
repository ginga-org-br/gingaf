#ifndef _CRT_SECURE_NO_WARNINGS
#define _CRT_SECURE_NO_WARNINGS
#endif
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <iostream>

#include "../../linux/runner/usage.h"
#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  CreateAndAttachConsole();

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  for (const auto& arg : command_line_arguments) {
    if (arg == "-h" || arg == "--help") {
      std::cout << kUsageMessage << std::endl;
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
  }

  bool has_env = false;
  for (const char* env_name : kGingaLaunchEnvVars) {
    const char* env_val = std::getenv(env_name);
    if (env_val != nullptr && env_val[0] != '\0') {
      has_env = true;
      break;
    }
  }

  if (command_line_arguments.empty() && !has_env) {
    std::cerr << kUsageMessage << std::endl;
    ::CoUninitialize();
    return EXIT_FAILURE;
  }

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"gingaf", origin, size)) {
    return EXIT_FAILURE;
  }
  if (show_command == SW_SHOWMAXIMIZED || show_command == SW_MAXIMIZE) {
    ShowWindow(window.GetHandle(), SW_MAXIMIZE);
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
