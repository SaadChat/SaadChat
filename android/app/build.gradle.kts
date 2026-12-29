plugins {
    // Android's version is declared in settings (marker now resolves from the
    // explicit Google Maven repo there). The Flutter plugin id resolves from
    // the included flutter_tools build.
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// google-services has no DSL block in this file, so apply() in the body is fine.
apply(plugin = "com.google.gms.google-services")

android {
    namespace = "com.saad.saadchat"
    compileSdk = flutter.compileSdkVersion
    // NDK intentionally NOT set: this app has no native C++ code (pure Dart +
    // prebuilt plugin .so files), so AGP does not need an NDK. Setting
    // ndkVersion would make sdkmanager try to download + license-accept a
    // ~1 GB NDK, which cannot run non-interactively through this proxy.

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true    }

    // AGP 9.3.1's release lint (lintVitalAnalyzeRelease) crashes on JDK 17
    // with NoSuchMethodError: List.removeLast() (a Java 21 API) while parsing
    // Firebase's Kotlin files — a lint-tool bug, not an app-code problem
    // (the app itself compiles fine). Release lint adds no value here, so
    // skip it; the app code is already verified by flutter analyze (0 errors).
    lint {
        checkReleaseBuilds = false
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.saad.saadchat"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // libsignal needs Android 7.0 (API 24) or newer.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Ship arm64-v8a native libs only (Saad's phone + Vivo Y17s are 64-bit).
        // Without this, AGP still packages the Agora AARs' prebuilt .so files
        // for all 3 ABIs even with --target-platform android-arm64 — that is
        // why the "arm64" APK was still 215 MB (arm64 92 MB + armeabi 56 MB +
        // x86_64 53 MB of .so files). This filter drops the other two.
        ndk {
            abiFilters += "arm64-v8a"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // (Before you publish: make your own keystore. A debug-signed app can be re-signed by anybody.)

            // Hardening against reverse engineering: R8 shrinks and obfuscates the Java/Kotlin code
            // (class and method names become a, b, c...) and removes unused resources.
            // Rules that keep Agora and the plugins working: android/app/proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
