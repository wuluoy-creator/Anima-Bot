#include "crash_channel.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include "engine_channel_lifetime.h"

#include <memory>
#include <string>
#include <variant>

namespace {

std::shared_ptr<flutter::MethodChannel<flutter::EncodableValue>>
    g_animabot_crash_channel;

/// Converts UTF-8 crash details into a Windows wide string.
std::wstring Utf8ToWide(const std::string& value) {
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                       value.data(), static_cast<int>(value.size()),
                                       nullptr, 0);
  std::wstring result(size, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                      static_cast<int>(value.size()), result.data(), size);
  return result;
}

/// Reads the crash details string from a Flutter method call.
const std::string* CrashDetails(
    const flutter::MethodCall<flutter::EncodableValue>& method_call) {
  const auto* arguments = std::get_if<flutter::EncodableMap>(method_call.arguments());
  if (arguments == nullptr) {
    return nullptr;
  }
  const auto found = arguments->find(flutter::EncodableValue("details"));
  if (found == arguments->end()) {
    return nullptr;
  }
  return std::get_if<std::string>(&found->second);
}

/// Unregisters one crash channel while its Flutter messenger is valid.
void ShutdownAnimaBotCrashChannelInstance(
    const std::shared_ptr<flutter::MethodChannel<flutter::EncodableValue>>&
        channel) {
  channel->SetMethodCallHandler(nullptr);
  if (g_animabot_crash_channel == channel) {
    g_animabot_crash_channel.reset();
  }
}

}  // namespace

/// Presents a native Windows crash dialog with the supplied details.
void ShowAnimaBotWindowsCrashScreen(const std::string& details) {
  const std::wstring message = Utf8ToWide(details);
  MessageBoxW(nullptr, message.c_str(), L"Anima-Bot has stopped",
              MB_OK | MB_ICONERROR | MB_TASKMODAL | MB_SETFOREGROUND);
}

/// Registers the Flutter crash presentation channel for this engine.
void RegisterAnimaBotCrashChannel(flutter::FlutterEngine* engine) {
  auto channel = std::make_shared<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "animabot/crash",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& method_call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (method_call.method_name() != "present") {
          result->NotImplemented();
          return;
        }
        const std::string* details = CrashDetails(method_call);
        if (details == nullptr) {
          result->Error("INVALID_ARGS", "present requires crash details");
          return;
        }
        ShowAnimaBotWindowsCrashScreen(*details);
        result->Success();
      });
  g_animabot_crash_channel = channel;
  RegisterAnimaBotEngineChannelShutdown(
      engine, [channel]() { ShutdownAnimaBotCrashChannelInstance(channel); });
}

/// Releases the crash channel while the Flutter engine messenger is valid.
void ShutdownAnimaBotCrashChannel() {
  if (g_animabot_crash_channel) {
    ShutdownAnimaBotCrashChannelInstance(g_animabot_crash_channel);
  }
}
