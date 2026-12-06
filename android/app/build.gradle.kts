import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// --dart-define values: the Flutter tool passes them as the `dart-defines` project property (comma-separated,
// each entry base64 of KEY=VALUE). White-label values read here (every one is validated; an invalid value is ignored with
// a warning and the default below is used, so a plain build without defines is unchanged):
//   APP_SCHEME  deep-link scheme (default appcanvas)          -> manifest placeholder appScheme
//   APP_NAME    launcher label (default appcanvas_app)         -> manifest placeholder appName
//   APP_ID      Android applicationId (default com.taqnix.appcanvas_app); `namespace` and the Kotlin package never change
// tool/brand.dart prints the matching build command; docs: README.md "Branding your app".
val dartDefines: Map<String, String> = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.mapNotNull { entry ->
        runCatching { String(Base64.getDecoder().decode(entry), Charsets.UTF_8) }.getOrNull()
    }
    ?.mapNotNull { pair ->
        val i = pair.indexOf('=')
        if (i <= 0) null else pair.substring(0, i) to pair.substring(i + 1)
    }
    ?.toMap()
    ?: emptyMap()
val appScheme: String = dartDefines["APP_SCHEME"]
    ?.takeIf { Regex("^[a-z][a-z0-9+.-]*$").matches(it) }
    ?: "appcanvas"

val defaultAppName = "appcanvas_app"
val defaultAppId = "com.taqnix.appcanvas_app"

// Launcher label: 1-30 characters, no control / format characters, no < > " ' & ` $ \ and no "//" (they would break the
// manifest XML, the placeholder syntax or the iOS xcconfig file), not starting with @ or ? (Android reads those as resource
// references). Same rule as tool/brand.dart (nameError) and ios/Flutter/AppBrand.xcconfig.
val badNameChars = Regex("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}<>\"'&`$\\\\]")
fun validAppName(value: String): Boolean =
    value.isNotEmpty() && value.codePointCount(0, value.length) <= 30 &&
        !badNameChars.containsMatchIn(value) && !value.contains("//") && !value.startsWith("@") && !value.startsWith("?")

val appName: String = dartDefines["APP_NAME"]?.trim().let { raw ->
    when {
        raw == null -> defaultAppName
        validAppName(raw) -> raw
        else -> {
            logger.warn("AppCanvas: APP_NAME is empty, longer than 30 characters or contains characters that are not allowed " +
                "(control characters, < > \" ' & ` $ \\ //, a leading @ or ?); using '$defaultAppName'.")
            defaultAppName
        }
    }
}

// Android applicationId (the package the store and the device know the app by).
val appId: String = dartDefines["APP_ID"].let { raw ->
    when {
        raw == null -> defaultAppId
        Regex("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+$").matches(raw) -> raw
        else -> {
            logger.warn("AppCanvas: APP_ID '$raw' is not a valid Android package name (like com.mystore.app: lower-case " +
                "letters, digits and underscores, at least two parts separated by dots, every part starting with a letter); " +
                "using '$defaultAppId'.")
            defaultAppId
        }
    }
}

// Release signing: android/key.properties (never committed; template in android/key.properties.example).
// Without it a release build falls back to the DEBUG key so local `flutter run --release` works — such a build
// must never be uploaded to a store.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) FileInputStream(keystorePropertiesFile).use { load(it) }
}
val hasReleaseKey = keystorePropertiesFile.exists()

android {
    namespace = "com.taqnix.appcanvas_app"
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
        // The store identity of the app: --dart-define=APP_ID=com.mystore.app (see above). `namespace` (the R class and
        // the Kotlin package of MainActivity) intentionally stays com.taqnix.appcanvas_app: that is the standard way to
        // rename an Android app without touching its code.
        applicationId = appId
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appScheme"] = appScheme
        manifestPlaceholders["appName"] = appName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
