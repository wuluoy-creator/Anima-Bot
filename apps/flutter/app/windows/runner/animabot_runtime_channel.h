#ifndef RUNNER_ANIMABOT_RUNTIME_CHANNEL_H_
#define RUNNER_ANIMABOT_RUNTIME_CHANNEL_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

/// Ends the owning message loop without invoking the window's close-to-tray policy.
inline bool RequestAnimaBotApplicationExit(DWORD platform_thread_id) {
  return platform_thread_id != 0 &&
         ::PostThreadMessage(platform_thread_id, WM_QUIT, 0, 0) != 0;
}

/// Registers the runtime channel for one Flutter engine and native window.
void RegisterAnimaBotRuntimeChannel(flutter::FlutterEngine* engine, HWND window);

/// Stops runtime worker activity before bridge-library teardown.
void ShutdownAnimaBotRuntimeChannel();

/// Processes a queued runtime task message on the platform thread.
bool HandleAnimaBotRuntimeChannelWindowMessage(UINT message,
                                             WPARAM wparam,
                                             LPARAM lparam,
                                             LRESULT* result);

constexpr ULONG_PTR kAnimaBotNotificationActivationCopyData = 0x4F504E41;

/// Processes a cross-process notification activation delivered to the main window.
bool HandleAnimaBotNotificationActivationWindowMessage(UINT message,
                                                      WPARAM wparam,
                                                      LPARAM lparam,
                                                      LRESULT* result);

#endif  // RUNNER_ANIMABOT_RUNTIME_CHANNEL_H_
