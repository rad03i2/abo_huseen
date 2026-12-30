import java.util.Base64
plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Keep offline demo builds independent of the cloud project.
if (file("google-services.json").exists()) apply(plugin = "com.google.gms.google-services")

android {
    sourceSets["main"].java.srcDir("../../../../packages/design_system/android")
    sourceSets["main"].res.srcDir("../../../../packages/design_system/android/res")
    namespace = "iq.sijil.worker"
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
        val defines = (project.findProperty("dart-defines") as? String).orEmpty().split(",")
            .map { String(Base64.getDecoder().decode(it)) }
        manifestPlaceholders["localDemo"] = !defines.contains("APP_MODE=SUPABASE")
        if (defines.contains("APP_MODE=SUPABASE")) {
            check(project.file("google-services.json").isFile) { "Firebase Android configuration required" }
        }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "iq.sijil.worker"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseKeystore = System.getenv("SIJIL_KEYSTORE")
    val releasePassword = System.getenv("SIJIL_KEY_PASSWORD")
    signingConfigs {
        if (releaseKeystore != null && releasePassword != null) {
            create("sijilRelease") {
                storeFile = file(releaseKeystore)
                storePassword = releasePassword
                keyAlias = "sijil"
                keyPassword = releasePassword
            }
        }
    }
    packaging { jniLibs { excludes += "lib/x86/*.so" } }
    buildTypes {
        release {
            proguardFiles("webrtc.pro")
            signingConfig = signingConfigs.getByName(if (releaseKeystore != null && releasePassword != null) "sijilRelease" else "debug")
        }
    }
}

flutter {
    source = "../.."
}


dependencies {
    implementation("io.github.webrtc-sdk:android:150.7871.10")
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    implementation("com.google.zxing:core:3.5.3")
    implementation(platform("com.google.firebase:firebase-bom:35.3.0"))
    implementation("com.google.firebase:firebase-messaging")
    implementation("androidx.work:work-runtime:2.10.1")
}
