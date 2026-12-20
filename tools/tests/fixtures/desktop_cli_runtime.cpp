// Test ABI library: verifies a console launcher can run without Flutter installed.
#include <iostream>
#include <string>
#include <windows.h>
#include <shellapi.h>

/// Echoes the native process arguments, App root, and redirected input through the CLI ABI.
extern "C" __declspec(dllexport) int animabot_desktop_cli_main(const char* root) {
  std::cout << root << '\n';
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  for (int index = 1; index < argc; ++index) {
    const int length = WideCharToMultiByte(CP_UTF8, 0, argv[index], -1,
                                          nullptr, 0, nullptr, nullptr);
    std::string value(length, '\0');
    WideCharToMultiByte(CP_UTF8, 0, argv[index], -1, value.data(), length, nullptr, nullptr);
    value.pop_back();
    std::cout << value << '\n';
  }
  LocalFree(argv);
  std::string input;
  std::getline(std::cin, input);
  std::cout << input << '\n';
  std::cerr << "runtime stderr\n";
  return 23;
}
