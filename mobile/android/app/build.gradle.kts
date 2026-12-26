import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Chat alerts: the club's Firebase file, which isn't in the repository (docs/chat-alerts.md). Without it the app is built without alerts.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// The club's own signing key (docs/first-member-app.md). The file and the key stay on the owner's PC, never in the repository.
// Without them the build is signed with the debug key and is only good for a test.
val keyFile = System.getenv("ANCHORCLUB_KEY_PROPERTIES")?.let { File(it) } ?: rootProject.file("key.properties")
val clubKey = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

android {
    namespace = "club.anchorclub.anchorclub_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "club.anchorclub.anchorclub_mobile"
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

    signingConfigs {
        if (!clubKey.isEmpty) create("club") {
            storeFile = keyFile.absoluteFile.parentFile.resolve(clubKey.getProperty("storeFile"))
            storePassword = clubKey.getProperty("storePassword")
            keyAlias = clubKey.getProperty("keyAlias")
            keyPassword = clubKey.getProperty("storePassword")
        }
    }

    // Android's own code check ("lint") needs Java 21 for one of its parts and stops a release build with Java 17, which this project uses:
    // "NoSuchMethodError ... java.util.List.removeLast()" in firebase_core. It only looks at the code and changes nothing in the app.
    lint {
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (clubKey.isEmpty) "debug" else "club")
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
