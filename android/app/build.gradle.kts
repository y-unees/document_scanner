import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is read from android/key.properties (git-ignored, never
// committed). Without it, release builds keep using the local debug key so
// existing debug-signed installs can still be upgraded in place.
val releaseKey = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// Optional single-ABI release build, set by tool/build_release.ps1 with
// `flutter build apk -P scanflowAbi=<abi>`. Without it, release builds keep every ABI
// (including x86_64 for emulators). No ABI split is used, so the version code
// is not offset per ABI.
val releaseAbi = providers.gradleProperty("scanflowAbi").orNull?.also {
    require(it in setOf("arm64-v8a", "armeabi-v7a", "x86_64")) { "Unsupported ABI: $it" }
}

android {
    namespace = "app.scanflow.scanflow"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Keep this id: changing it would install ScanFlow as a separate app.
        applicationId = "app.scanflow.scanflow"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Compress native libraries for smaller downloads. Android extracts the
    // device's ABI on install.
    packaging {
        jniLibs { useLegacyPackaging = true }
    }

    signingConfigs {
        if (!releaseKey.isEmpty) {
            create("release") {
                storeFile = file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            proguardFiles("proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
            // Runs after the Flutter plugin sets its default ABI filters.
            if (releaseAbi != null) {
                ndk.abiFilters.clear()
                ndk.abiFilters += releaseAbi
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.23.2")
    implementation("com.google.zxing:core:3.5.4")
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
}

