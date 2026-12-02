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

  const char* flutter_switches = std::getenv("FLUTTER_ENGINE_SWITCHES");
  bool has_flutter_run =
      (flutter_switches != nullptr && flutter_switches[0] != '\0');

  if (command_line_arguments.empty() && !has_flutter_run) {
    std::cerr << kUsageMessage << std::endl;
    ::CoUninitialize();
    return EXIT_FAILURE;
  }

  bool headless = false;
  for (size_t i = 0; i < command_line_arguments.size(); ++i) {
    const auto& arg = command_line_arguments[i];
    if (arg == "--print-config") {
      headless = true;
      break;
    }
    if ((arg == "-c" || arg == "--config") &&
        i + 1 < command_line_arguments.size()) {
      if (isHeadlessConfigToken(command_line_arguments[i + 1])) {
        headless = true;
        break;
      }
      continue;
    }
    if (arg.rfind("--config=", 0) == 0) {
      if (isHeadlessConfigToken(arg.substr(9))) {
        headless = true;
        break;
      }
      continue;
    }
    if (arg.rfind("-c=", 0) == 0) {
      if (isHeadlessConfigToken(arg.substr(3))) {
        headless = true;
        break;
      }
      continue;
    }
    if (!arg.empty() && arg[0] != '-' && isHeadlessConfigToken(arg)) {
      headless = true;
      break;
    }
  }

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, headless);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"gingaf", origin, size)) {
    return EXIT_FAILURE;
  }
  if (!headless &&
      (show_command == SW_SHOWMAXIMIZED || show_command == SW_MAXIMIZE)) {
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
