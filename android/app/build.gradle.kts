import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The store key's location and passwords, kept out of git (see docs/release.md).
val storeKey = Properties().apply {
    rootProject.file("key.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}

android {
    namespace = "io.github.shivanjayb.clothesly"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Permanent once the app is on Google Play.
        applicationId = "io.github.shivanjayb.clothesly"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Read in place from the app's file, which a compressed one can't be.
    androidResources {
        noCompress += "tflite"
    }

    signingConfigs {
        if (!storeKey.isEmpty) create("release") {
            storeFile = file(storeKey.getProperty("storeFile"))
            storePassword = storeKey.getProperty("storePassword")
            keyAlias = storeKey.getProperty("keyAlias")
            keyPassword = storeKey.getProperty("keyPassword")
        }
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }

    buildTypes {
        release {
            // Without key.properties (CI, contributors) the test key signs it, which Google Play refuses.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // Google Play wants less than 10 MB of code, and unused parts of libraries made it 14.
            // R8 takes those out. What is found by name must be listed in proguard-rules.pro,
            // or photo reading breaks, and only in release builds.
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Would save less than 1 MB of pictures and texts, and can drop one that is found by name.
            isShrinkResources = false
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
    // Bundled models: photos are read on the phone, offline.
    implementation("com.google.mlkit:face-detection:16.1.7")
    implementation("com.google.mlkit:pose-detection:18.0.0-beta5")
    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta6")
    // Runs the models in assets/garments.
    implementation("com.google.ai.edge.litert:litert:1.4.2")

    // Runs the reminder's alarms on a pretend phone (src/test). Not in the app.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
}
