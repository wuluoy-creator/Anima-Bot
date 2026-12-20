# AndroidRuntimeHost methods are resolved by Rust through JNI GetMethodID.
# Their Java names and descriptors are an ABI shared with the native bridge.
-keepclassmembers class com.animabot.AndroidRuntimeHost {
    public *** *(...);
}

# AnimaBotRuntimeNative methods are exported by libanimabot_flutter_bridge with exact JNI symbol names.
-keep class com.animabot.AnimaBotRuntimeNative {
    *;
}
-keep class com.animabot.PeerDocuments { native <methods>; }

# Shizuku's direct process API launches this standalone terminal entry point by name.
-keep class com.animabot.AndroidTerminalProcess {
    *;
}

# Root-backed Shizuku launches this class directly through app_process without a UserService.
-keep class com.animabot.AndroidShellCommand {
    *;
}

# Root launches the managed rootfs entry point by its exact JVM name.
-keep class com.animabot.AndroidTerminalStorage {
    *;
}

# Root launches the chroot identity boundary by its exact JVM and JNI names.
-keep class com.animabot.AndroidChrootProcess {
    *;
}

# Sherpa ONNX JNI resolves binding classes, constructors, fields, and methods by exact JVM names.
-keep class com.k2fsa.sherpa.onnx.** {
    *;
}
