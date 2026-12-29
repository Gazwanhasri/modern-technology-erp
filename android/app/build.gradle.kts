import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasKeystoreProperties = keystorePropertiesFile.exists()
if (hasKeystoreProperties) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val allowDebugReleaseSigning =
    (findProperty("allowDebugReleaseSigning")?.toString()?.toBoolean() == true) ||
        (System.getenv("CI")?.toBoolean() == true)

fun requireKeystoreProperty(name: String): String {
    val value = keystoreProperties.getProperty(name)?.trim()
    if (value.isNullOrEmpty()) {
        throw GradleException("Missing required property '$name' in android/key.properties")
    }
    return value
}

android {
    namespace = "com.moderntech.modern_tech_erp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.moderntech.modern_tech_erp"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasKeystoreProperties) {
            create("release") {
                keyAlias = requireKeystoreProperty("keyAlias")
                keyPassword = requireKeystoreProperty("keyPassword")
                storePassword = requireKeystoreProperty("storePassword")
                val storeFilePath = requireKeystoreProperty("storeFile")
                val resolvedStoreFile = rootProject.file(storeFilePath)
                if (!resolvedStoreFile.exists()) {
                    throw GradleException("Keystore file not found: ${resolvedStoreFile.path}")
                }
                storeFile = resolvedStoreFile
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                hasKeystoreProperties -> signingConfigs.getByName("release")
                allowDebugReleaseSigning -> {
                    logger.warn("WARNING: Signing release build with DEBUG key (CI/override mode).")
                    signingConfigs.getByName("debug")
                }
                else -> throw GradleException(
                    "Release signing is not configured. Add android/key.properties " +
                        "or pass -PallowDebugReleaseSigning=true for non-production test builds."
                )
            }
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
