// Signature de publication : clé fixe fournie par l'environnement (CI) ; sans elle,
// repli sur la clé de débogage (développement local). Voir docs/operations/SIGNATURE_ANDROID.md.
val releaseKeystore: String? = System.getenv("ANDROID_KEYSTORE_PATH")

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.fasosoft.burkibuy"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Identifiant définitif (16/12/2026), définitif dès la publication Play Store.
        applicationId = "com.fasosoft.burkibuy"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26 // Android 8.0, décision du 13/12/2026
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // APK deux fois plus léger à télécharger : les moteurs (Dart et Flutter) sont compressés dans le fichier, et le
    // téléphone n'extrait que le sien à l'installation. Sans effet sur le Play Store, qui compresse déjà.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    // Lot S1 (F7) : en intégration continue, jamais d'APK de diffusion signé avec la clé de débogage.
    if (releaseKeystore == null && System.getenv("CI") == "true" &&
        gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
    ) {
        throw GradleException("Clé de signature BurkiBuy absente (ANDROID_KEYSTORE_PATH) : APK refusé en intégration continue.")
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                // Clé PKCS12 : le mot de passe de la clé est celui du fichier (ANDROID_KEY_PASSWORD inutile).
                keyPassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (releaseKeystore != null) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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
