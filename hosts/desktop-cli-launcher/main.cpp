// Native console boundary for the Core already shipped in the desktop App.
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

#include <windows.h>
#include <shellapi.h>

namespace fs = std::filesystem;
using CliMain = int (*)(const char*);

/// Encodes one Windows argument without changing quotes, spaces, or trailing backslashes.
std::wstring QuoteArgument(const std::wstring& value) {
  std::wstring result = L"\"";
  size_t backslashes = 0;
  for (wchar_t character : value) {
    if (character == L'\\') {
      ++backslashes;
      continue;
    }
    result.append(character == L'"' ? backslashes * 2 + 1 : backslashes, L'\\');
    result += character;
    backslashes = 0;
  }
  result.append(backslashes * 2, L'\\');
  return result + L'"';
}

/// Runs installed aliases through the App launcher so all native hosts see the App directory.
int RunAppLauncher(const fs::path& launcher) {
  int count = 0;
  wchar_t** arguments = CommandLineToArgvW(GetCommandLineW(), &count);
  if (arguments == nullptr) throw std::runtime_error("Cannot read desktop CLI arguments");
  std::wstring command = QuoteArgument(launcher.wstring());
  for (int index = 1; index < count; ++index) command += L" " + QuoteArgument(arguments[index]);
  LocalFree(arguments);
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESTDHANDLES;
  startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
  startup.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
  startup.hStdError = GetStdHandle(STD_ERROR_HANDLE);
  PROCESS_INFORMATION process{};
  if (!CreateProcessW(launcher.c_str(), command.data(), nullptr, nullptr,
                      TRUE, 0, nullptr, nullptr, &startup, &process)) {
    throw std::runtime_error("Cannot start the bound desktop App launcher");
  }
  WaitForSingleObject(process.hProcess, INFINITE);
  DWORD code = 1;
  GetExitCodeProcess(process.hProcess, &code);
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);
  return static_cast<int>(code);
}

/// Resolves the actual process executable without depending on PATH or the working directory.
fs::path ExecutablePath() {
  std::vector<wchar_t> buffer(32768);
  const DWORD length = GetModuleFileNameW(nullptr, buffer.data(),
                                         static_cast<DWORD>(buffer.size()));
  if (length == 0 || length == buffer.size()) {
    throw std::runtime_error("Cannot resolve desktop CLI executable");
  }
  return fs::path(std::wstring(buffer.data(), length));
}

/// Loads the exact App library selected by the launcher's required runtime binding.
CliMain LoadCli(const fs::path& root) {
  const fs::path library = root / L"animabot_flutter_bridge.dll";
  HMODULE handle = LoadLibraryExW(library.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  if (handle == nullptr) {
    throw std::runtime_error("Cannot load desktop Core library (Windows error " +
                             std::to_string(GetLastError()) + ")");
  }
  const auto entry = reinterpret_cast<CliMain>(
      GetProcAddress(handle, "animabot_desktop_cli_main"));
  if (entry == nullptr) {
    throw std::runtime_error("Desktop Core has no command-line entry point; update the App");
  }
  // Keep the library loaded until process exit: the runtime can own worker threads.
  return entry;
}

/// Enters command-line mode directly, preserving the process arguments, console, and exit status.
int main() {
  try {
    const fs::path executable = ExecutablePath();
    fs::path binding = executable;
    binding.replace_extension(".runtime");
    std::ifstream input(binding, std::ios::binary);
    std::string configured_root;
    if (!std::getline(input, configured_root) || configured_root.empty()) {
      throw std::runtime_error("Desktop CLI runtime binding is missing or empty");
    }
    if (configured_root.back() == '\r') configured_root.pop_back();
    if (configured_root.empty()) {
      throw std::runtime_error("Desktop CLI runtime binding is empty");
    }
    const fs::path root = fs::canonical(executable.parent_path() / fs::u8path(configured_root));
    const fs::path app_launcher = root / ANIMABOT_DESKTOP_LAUNCHER;
    if (!fs::equivalent(executable, app_launcher)) {
      return RunAppLauncher(app_launcher);
    }
    const CliMain entry = LoadCli(root);
    return entry(root.u8string().c_str());
  } catch (const std::exception& error) {
    std::cerr << "animabot: " << error.what() << '\n';
    return 1;
  }
}
