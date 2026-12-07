import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val testAdmobAppId = "ca-app-pub-3940256099942544~3347511713"
val admobAppIdPattern = Regex("^ca-app-pub-\\d+~\\d+$")

fun resolveReleaseAdmobAppId(): String {
    val prop = project.findProperty("ADMOB_RELEASE_APP_ID")?.toString()?.trim().orEmpty()
    if (prop.isNotEmpty()) return prop
    return System.getenv("ADMOB_RELEASE_APP_ID")?.trim().orEmpty()
}

fun validateProductionAdmobAppId(candidate: String): String {
    val trimmed = candidate.trim()
    if (trimmed.isEmpty() ||
        trimmed == "YOUR_PRODUCTION_ADMOB_APP_ID" ||
        trimmed.startsWith("YOUR_PRODUCTION_")
    ) {
        throw GradleException(
            "Missing production AdMob App ID for release build. Pass " +
                "-PADMOB_RELEASE_APP_ID=ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY " +
                "(or set ADMOB_RELEASE_APP_ID in android/gradle.properties / environment)."
        )
    }
    if (trimmed == testAdmobAppId || trimmed.contains("3940256099942544")) {
        throw GradleException(
            "Invalid AdMob App ID '$trimmed' for release build: official Google test App IDs " +
                "cannot be packaged in release builds. Supply your production App ID via " +
                "-PADMOB_RELEASE_APP_ID=ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY."
        )
    }
    if (!admobAppIdPattern.matches(trimmed)) {
        throw GradleException(
            "Invalid ADMOB_RELEASE_APP_ID format ('$trimmed'). Expected format: " +
                "ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY."
        )
    }
    return trimmed
}

android {
    namespace = "com.spentee.spentee"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.spentee.spentee"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            } else {
                throw GradleException("Release build requires android/key.properties. Please configure production release signing credentials.")
            }
        }
    }

    buildTypes {
        debug {
            // Official Google AdMob test App ID for debug/development builds
            manifestPlaceholders["ADMOB_APP_ID"] = testAdmobAppId
        }
        release {
            // Never embed placeholder or test App IDs into merged release manifest;
            // gradle.taskGraph.whenReady fails release builds early unless a valid production ID is set.
            val candidateReleaseAppId = resolveReleaseAdmobAppId()
            val hasValidReleaseAppId =
                admobAppIdPattern.matches(candidateReleaseAppId) &&
                !candidateReleaseAppId.contains("3940256099942544") &&
                candidateReleaseAppId != "YOUR_PRODUCTION_ADMOB_APP_ID" &&
                !candidateReleaseAppId.startsWith("YOUR_PRODUCTION_")
            manifestPlaceholders["ADMOB_APP_ID"] =
                if (hasValidReleaseAppId) candidateReleaseAppId else ""
            isMinifyEnabled = true
            isShrinkResources = true
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
            signingConfig = signingConfigs.getByName("release")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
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

apply(plugin = "com.google.gms.google-services")

gradle.taskGraph.whenReady {
    val hasReleaseTask = allTasks.any { task ->
        task.project == project && task.name.contains("Release")
    }
    if (hasReleaseTask) {
        validateProductionAdmobAppId(resolveReleaseAdmobAppId())
    }
}
