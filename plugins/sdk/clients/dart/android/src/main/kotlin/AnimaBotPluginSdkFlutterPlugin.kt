package animabot.plugin.sdk.flutter

import io.flutter.embedding.engine.plugins.FlutterPlugin
import animabot.plugin.sdk.AnimaBotPluginSdkHost
import animabot.plugin.sdk.AnimaBotPluginSdkAndroidHost

/** Registers the Android Context for the same native SDK library used by Dart FFI. */
class AnimaBotPluginSdkFlutterPlugin : FlutterPlugin {
    private var client: AnimaBotPluginSdkAndroidHost? = null

    /** Supplies Android activation to the Rust host before Dart opens a session. */
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val created = AnimaBotPluginSdkAndroidHost(binding.applicationContext)
        AnimaBotPluginSdkHost.installAndroidClient(created)
        client = created
    }

    /** Releases the process binding when this Flutter engine detaches. */
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        client?.close()
        client = null
    }
}
