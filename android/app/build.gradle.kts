import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun signingValue(propertyName: String, envName: String): String? =
    keystoreProperties.getProperty(propertyName)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envName)?.takeIf { it.isNotBlank() }

val releaseStoreFilePath = signingValue("storeFile", "FITTRACK_KEYSTORE_PATH")
val releaseStorePassword = signingValue("storePassword", "FITTRACK_KEYSTORE_PASSWORD")
val releaseKeyAlias = signingValue("keyAlias", "FITTRACK_KEY_ALIAS")
val releaseKeyPassword = signingValue("keyPassword", "FITTRACK_KEY_PASSWORD")
val hasReleaseSigning =
    releaseStoreFilePath != null &&
        releaseStorePassword != null &&
        releaseKeyAlias != null &&
        releaseKeyPassword != null
val releaseStoreFile = releaseStoreFilePath?.let { rootProject.file(it) }
val releaseKeystoreExists = releaseStoreFile?.isFile == true
val isReleaseTaskRequested =
    gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }

android {
    namespace = "com.example.fittrack"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // RELEASE BLOCKER (FT11-REL-01): Replace placeholder "com.example.fittrack" with the
        // owner's permanent production application ID before store release. Changing it requires
        // coordinated updates across android/app/build.gradle.kts,
        // android/app/src/main/AndroidManifest.xml, MainActivity.kt package/path,
        // lib/core/config/supabase_config.dart, ios/Runner/Info.plist,
        // ios/Runner.xcodeproj/project.pbxproj, and the Supabase Auth redirect allowlist.
        applicationId = "com.example.fittrack"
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
        if (hasReleaseSigning && releaseKeystoreExists) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Fail closed: never fall back to debug signing for release builds.
            // Supply android/key.properties (see android/key.properties.example) or
            // FITTRACK_KEYSTORE_PATH / FITTRACK_KEYSTORE_PASSWORD / FITTRACK_KEY_ALIAS /
            // FITTRACK_KEY_PASSWORD environment variables.
            if (hasReleaseSigning && releaseKeystoreExists) {
                signingConfig = signingConfigs.getByName("release")
            } else if (isReleaseTaskRequested) {
                val reason = if (!hasReleaseSigning) {
                    "missing storeFile/storePassword/keyAlias/keyPassword"
                } else {
                    "configured keystore file was not found at '${releaseStoreFile?.path}'"
                }
                throw GradleException(
                    "Release signing is not configured ($reason). " +
                        "Provide android/key.properties (gitignored) or FITTRACK_KEYSTORE_* " +
                        "environment variables. Refusing to fall back to debug signing.",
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

dependencies {
    testImplementation("junit:junit:4.13.2")
}
