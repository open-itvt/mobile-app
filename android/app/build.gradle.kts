import java.util.Properties
import java.io.FileInputStream
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
android {
    namespace = "my.itvt"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    flavorDimensions += "version"
    productFlavors {
        create("mobile") {
            dimension = "version"
            applicationId = "my.itvt"
            versionCode = flutter.versionCode
            versionName = flutter.versionName
        }
        create("tv") {
            dimension = "version"
            applicationIdSuffix = ".tv"
            versionNameSuffix = "-tv"
            minSdk = flutter.minSdkVersion
        }
        create("tv_nomedialib") {
            dimension = "version"
            applicationIdSuffix = ".tv.nomedialib"
            versionNameSuffix = "-tv-nomedialib"
            minSdk = flutter.minSdkVersion
        }
    }

    defaultConfig {
        applicationId = "my.itvt"
        // Zmieniono na 26 ze względu na wymagania Jetty w media_cast_dlna
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // without this the TV flavors get an empty version name
        versionName = flutter.versionName
        // shown in the app's version dialog
        buildConfigField("String", "APP_VERSION", "\"${flutter.versionName}\"")
        buildConfigField("long", "BUILD_TIME", "${System.currentTimeMillis()}L")
    }

    buildFeatures {
        buildConfig = true
    }





    signingConfigs {
        create("release") {
            if (!keystorePropertiesFile.exists()) return@create
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appName"] = "iTVT Debug"
        }
        getByName("release") {
            // without key.properties the build is signed with the local debug key
            signingConfig = signingConfigs.getByName(if (keystorePropertiesFile.exists()) "release" else "debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            manifestPlaceholders["appName"] = "iTVT"
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
    implementation("com.google.android.gms:play-services-cast-framework:21.4.0")
}

flutter {
    source = "../.."
}
