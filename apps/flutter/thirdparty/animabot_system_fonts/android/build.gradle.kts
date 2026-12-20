group = "com.animabot.system_fonts"
version = "0.1.0"
plugins { id("com.android.library") }
android {
    namespace = "com.animabot.system_fonts"
    compileSdk = flutter.compileSdkVersion
    defaultConfig { minSdk = 24 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
