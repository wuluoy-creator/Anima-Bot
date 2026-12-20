#pragma once
#include <flutter_plugin_registrar.h>
#ifdef FLUTTER_PLUGIN_IMPL
#define ANIMABOT_FONTS_EXPORT __declspec(dllexport)
#else
#define ANIMABOT_FONTS_EXPORT __declspec(dllimport)
#endif
#ifdef __cplusplus
extern "C" {
#endif
ANIMABOT_FONTS_EXPORT void AnimaBotSystemFontsPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);
#ifdef __cplusplus
}
#endif
