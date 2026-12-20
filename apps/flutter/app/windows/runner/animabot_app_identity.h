#ifndef RUNNER_ANIMABOT_APP_IDENTITY_H_
#define RUNNER_ANIMABOT_APP_IDENTITY_H_

#ifdef ANIMABOT_DEBUG_VARIANT
#define ANIMABOT_APP_NAME "Anima-Bot Debug"
#define ANIMABOT_APP_USER_MODEL_ID "com.animabot.debug"
#define ANIMABOT_URI_SCHEME "animabot-debug"
#define ANIMABOT_PLUGIN_SDK_INSTANCE "debug"
#define ANIMABOT_DEBUG_ENV_VALUE "1"
#else
#define ANIMABOT_APP_NAME "Anima-Bot"
#define ANIMABOT_APP_USER_MODEL_ID "com.animabot"
#define ANIMABOT_URI_SCHEME "animabot"
#define ANIMABOT_PLUGIN_SDK_INSTANCE ""
#define ANIMABOT_DEBUG_ENV_VALUE "0"
#endif

#define ANIMABOT_WIDEN_LITERAL(value) L##value
#define ANIMABOT_WIDEN(value) ANIMABOT_WIDEN_LITERAL(value)

#endif
