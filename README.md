# AppCanvas for Odoo: the Flutter app

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?logo=flutter)
![Odoo](https://img.shields.io/badge/Odoo-20-875A7B)

> Free, open-source Flutter app (Android and iOS) for **AppCanvas for Odoo**. Source code: MIT.
> The Odoo module it connects to, with the drag-and-drop designer, is a separate paid product (`taqnix_appcanvas`).

| | |
|---|---|
| **You need** | the AppCanvas for Odoo module (`taqnix_appcanvas`) installed on your Odoo 20 server, with the eCommerce app (`website_sale`) |
| **Odoo module** | Odoo App Store: _link added after publishing_, or [Taqnix store](https://shop.taqnix.com) |
| **What the app does** | draws the design you publish from the AppCanvas designer in Odoo: layout, theme, navigation and texts change when you press Publish, without an app-store update |
| **Flutter / Dart** | Flutter 3.41 or newer (Dart 3.11) |
| **Licence** | [MIT](LICENSE). It covers this app only: the Odoo module (`taqnix_appcanvas`, with the designer) is a separate, paid product under OPL-1. Third-party packages keep their own licences (the app's "Open source licences" screen lists them). |

Not verified: the app was run on the iOS simulator only, never on Android and never with a real payment gateway.
Support and questions: open an issue on this repository.

The `docs/` folder here holds the engine, icon, layout and build notes this app's code refers to. The two API documents named
below (`docs/SPEC.md` and `docs/ODOO_CONTRACT.md`) describe the server side and come with the Odoo module, not with this repository.

---

## The project

Server-driven storefront for Odoo 20 (eCommerce): the app renders the release published from the AppCanvas designer
(docs/ENGINE.md) and talks to the `/appcanvas/v1` REST API of the Odoo addon `taqnix_appcanvas` (docs/SPEC.md §6,
docs/ODOO_CONTRACT.md §2 and §4: where the contract and SPEC differ, the contract wins).

Check the backend first: the site must answer (HTTP 200 and JSON) before the app can show anything.

```
curl http://localhost:8071/appcanvas/v1/bootstrap                     # health check (an Odoo 20 site with the addon taqnix_appcanvas installed)
flutter run                                                           # iOS simulator: default SITE_URL http://localhost:8071
flutter run --dart-define=SITE_URL=http://localhost:8071              # the same, explicit
flutter run --dart-define=SITE_URL=https://shop.example.com           # any Odoo site that runs the addon
flutter run --dart-define=SITE_URL=http://10.0.2.2:8071               # Android emulator → the computer that runs your local Odoo
flutter run --dart-define=REST_BASE=/appcanvas/v1                     # the API path appended to SITE_URL (this is the default; override it only for a proxy prefix)
```

* `SITE_URL` is the Odoo base URL (no trailing slash); the app appends `REST_BASE`, so the default API root is `<SITE_URL>/appcanvas/v1`.
* Odoo picks the website from the request's host name (one app per website): use the host name that website answers to, and make
  sure the `web.base.url` / the website domain of that site is the same address as `SITE_URL`. The app only follows payment and
  status links that sit on the `SITE_URL` origin (see "Payments").
* A real Android device reaches a local Odoo through `adb reverse tcp:8071 tcp:8071` (then `SITE_URL=http://localhost:8071`).

The app follows the release's `features.darkMode` policy; `system` follows the phone
(`xcrun simctl ui <udid> appearance dark|light`).

## Release builds & security

```bash
# Android: App Bundle for Google Play, or one APK per CPU (the fat release APK is ~96 MB)
flutter build appbundle --release --dart-define=SITE_URL=https://shop.example.com
flutter build apk --release --split-per-abi --dart-define=SITE_URL=https://shop.example.com
# iOS: build, then archive and sign in Xcode (verified here with --no-codesign)
flutter build ios --release --dart-define=SITE_URL=https://shop.example.com
```

* **Signing (Android): release builds are currently signed with the DEBUG key unless `android/key.properties` exists.**
  Such a build must never be uploaded. Copy `android/key.properties.example` to `android/key.properties` (git-ignored, never
  commit it or the keystore) and fill in your upload key; `android/app/build.gradle.kts` picks it up automatically.
* **https only:** a release build whose `SITE_URL` is not https shows an "Insecure configuration" screen at startup unless
  built with `--dart-define=ALLOW_INSECURE_HTTP=true`. Android allows cleartext only in debug/profile builds
  (`src/debug|profile/res/xml/network_security_config.xml`); the payment WebView refuses http payment pages in release.
* **Deep-link scheme:** `--dart-define=APP_SCHEME=myshop` (default `appcanvas`) sets the Dart side and the Android intent filter
  (manifest placeholder `appScheme`, read from the dart-defines in Gradle). On iOS set the same value in
  `ios/Flutter/AppScheme.xcconfig` (Info.plist uses `$(APP_SCHEME)`). It must match the addon setting `app_scheme`.
  App name, package id, icon and splash: see "Branding your app: name, package id, icon and splash" below.
* **Preview links** (`<scheme>://preview?site=&api=&token=`; `api` is the REST base URL, the app derives `<site>/appcanvas/v1`
  from `site` itself and ignores it) always ask for confirmation (Cancel is the default) and are never taken
  from push notifications. A release build accepts only its own `SITE_URL` origin; debug/profile builds also accept https or
  localhost sites. A preview of another site only receives `GET /bootstrap`, `/screens/*`, `/preview/poll` — sign-in, cart,
  checkout, devices and events always go to the real store — and preview responses are never written to the release cache.
* **Payments:** the `order-complete` return link is only a hint; success is shown (and `purchase` tracked) only after the
  server's pay-status confirms the order is paid. The pay-status address the server sends must be on the `SITE_URL` origin (the
  app refuses any other host, so the bearer token never leaves your store). `cod` (pay on delivery) and `bacs` (bank transfer)
  complete natively; every other payment provider opens in the payment WebView.
* **Backups:** `android:allowBackup="false"` + data-extraction rules exclude all app data from cloud backup and device transfer.
  If the iOS keychain / Android keystore is unavailable, tokens live in memory and the app shows a one-time notice.

## Branding your app: name, package id, icon and splash

The project ships with a neutral blue placeholder brand (original artwork, no text) so a fresh checkout builds out of the box.
**Replace it before you publish.** Everything a buyer changes lives in a few small files, and one command applies it:

```bash
dart run tool/brand.dart \
  --name "My Shop" --id com.myshop.app --site-url https://shop.example.com \
  --icon logo_1024.png --icon-foreground logo_foreground.png --splash logo_white.png \
  --color '#1e88e5'
```

It validates everything first (nothing is touched when something is wrong), copies the pictures, rewrites the colours, runs the
two generators and **prints the exact release build commands for your brand**, ready to copy. `--dry-run` only reports.

### What each file does

| File | What |
|---|---|
| `assets/branding/icon.png` | The app icon: 1024 x 1024 PNG, full-bleed, no transparency. iOS icon and the plain Android icon |
| `assets/branding/icon_foreground.png` | Android adaptive icon foreground: 1024 x 1024 PNG, transparent background, artwork inside the centre circle of 626 px (about 61 % of the width) |
| `assets/branding/splash.png`, `splash_dark.png` | Logo of the native splash screen (light / dark): transparent PNG, 1152 x 1152 px, artwork in the centre |
| `flutter_launcher_icons.yaml` | Settings of the icon generator: paths and the adaptive-icon / iOS background colour (every line is commented) |
| `flutter_native_splash.yaml` | Settings of the splash generator: background colours (light / dark), paths (every line is commented) |
| `ios/Flutter/AppBrand.xcconfig` | iOS name under the icon (`APP_DISPLAY_NAME`) and bundle id (`APP_BUNDLE_ID`) |
| `ios/Flutter/AppScheme.xcconfig` | iOS deep-link scheme (`APP_SCHEME`) |
| `tool/brand.dart` | The one-command tool |

The pictures are only **sources**: the generators turn them into the native resources (`android/app/src/main/res/mipmap-*`,
`drawable-*`, `values*/styles.xml`, `ios/Runner/Assets.xcassets/AppIcon.appiconset`, `LaunchImage.imageset`,
`LaunchBackground.imageset`, `Base.lproj/LaunchScreen.storyboard`). They are not bundled into the app themselves.

### The one-command route: `tool/brand.dart`

```
dart run tool/brand.dart --help
```

| Option | Meaning |
|---|---|
| `--name` | App name under the icon, 1-30 characters. Not allowed: `< > " ' & $ \ //`, the backtick, control and invisible characters, a leading `@` or `?` (write Ali’s with a typographic apostrophe) |
| `--id` | Android `applicationId`, like `com.myshop.app` (lower-case letters, digits, underscores, at least two parts, every part starts with a letter). Also the iOS bundle id (underscores become hyphens; `--ios-id` overrides) |
| `--scheme` | Deep-link scheme (default `appcanvas`); must match the addon setting `app_scheme` |
| `--site-url` | Your Odoo site root, `https://...` (http gives a warning: a release build refuses it); no user name, password, query or fragment |
| `--icon` | App icon PNG, square, at least 512 px (1024 recommended) |
| `--icon-foreground` | Adaptive foreground PNG (optional). Without it the foreground is derived from `--icon` (shrunk by 16 %) and a warning says so |
| `--splash`, `--splash-dark` | Splash logo PNGs (optional). Without `--splash-dark` the light logo is used in dark mode too |
| `--color`, `--color-dark` | `#rrggbb` (quote it: an unquoted `#` starts a shell comment). Splash background and Android adaptive-icon background (and the colour iOS flattens a transparent icon onto); `--color-dark` is the dark-mode splash background (default: the same as `--color`) |
| `--dry-run` | Validate and show what would change; write nothing, run nothing |
| `--skip-generate` | Do not run the two generators |
| `--project` | (advanced) the app folder, default: the folder the script belongs to |

Every option is optional: only what you pass changes. `dart run tool/brand.dart` without options just runs the generators on the
current files. The tool is idempotent (a second run with the same arguments reports `unchanged`), writes only inside the project
(it refuses a symbolic link that leads out of it), never reads or prints secrets (no keystore, no environment, no credentials in
the site url), and needs no packages beyond the ones already in `pubspec.yaml`. Exit codes: `0` done, `1` a generator failed,
`2` the request is not valid (errors go to stderr, one `Error:` line each; warnings are printed as `Warning:`).

The tool rewrites **only** the colour lines of the two YAML files (comments stay), the two values of `AppBrand.xcconfig` and, with
`--scheme`, the one value of `AppScheme.xcconfig`. It also works around a bug of `flutter_launcher_icons` 0.14, which rewrites
the unrelated project setting `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES` in
`ios/Runner.xcodeproj/project.pbxproj` to `= AppIcon;`: the tool puts those lines back right after the icon generator ran.

### The manual route

1. Replace the pictures in `assets/branding/` (same file names), or change the paths in the YAML files.
2. Set the colours in `flutter_launcher_icons.yaml` (`adaptive_icon_background`, `background_color_ios`) and
   `flutter_native_splash.yaml` (`color`, `color_dark`, and the same two under `android_12`), always in quotes.
3. Run `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`.
   If you run them by hand, check `git diff ios/Runner.xcodeproj/project.pbxproj` afterwards (see above) or simply use
   `dart run tool/brand.dart` without options, which runs both and repairs that file.
4. Set the name, id and scheme as described next, then build.

### Which values are build-time defines and which are files

| Value | Android | iOS |
|---|---|---|
| Store address | `--dart-define=SITE_URL=https://...` | the same define |
| App name | `--dart-define=APP_NAME="My Shop"` (manifest placeholder `appName`; default `appcanvas_app`) | `APP_DISPLAY_NAME` in `ios/Flutter/AppBrand.xcconfig` (default `Appcanvas App`) |
| Package id | `--dart-define=APP_ID=com.myshop.app` (the `applicationId` only; default `com.taqnix.appcanvas_app`) | `APP_BUNDLE_ID` in `ios/Flutter/AppBrand.xcconfig` (default `com.taqnix.appcanvasApp`) |
| Deep-link scheme | `--dart-define=APP_SCHEME=myshop` | the same define **and** `APP_SCHEME` in `ios/Flutter/AppScheme.xcconfig` |
| Icon, splash, colours | generated files (run the generators **before** you build) | generated files |

The Gradle script validates `APP_NAME` (1-30 characters, no XML-breaking characters) and `APP_ID` (the Android package regex);
an invalid value is ignored and the default is used, so a typo can never break the build, but it can ship the default: check
the result (`aapt2 dump badging app-release.apk`, or "App info" on a phone). iOS does not read these two defines: it takes the
name and bundle id from `AppBrand.xcconfig` (the tool writes it). The Android `namespace` and the Kotlin package of `MainActivity`
stay `com.taqnix.appcanvas_app` on purpose: that is the standard way to rename an Android app without touching its code.

### The in-app splash / logo and the native splash

Two different screens, on purpose:

* The **native splash** (`flutter_native_splash.yaml`) is static. The operating system shows it for a moment during the **cold
  start**, before Flutter draws its first frame. It is baked into the app at build time and **cannot be changed from the designer**.
* The **in-app splash / logo** comes from the published release (`app.splash`, `app.logo`, edited in the designer). The app draws it
  after the engine has started, while it loads the release; it changes as soon as you publish, with no new build.

Give both the same background colour and logo so the start looks seamless: the native splash is what the first second shows.

### Image requirements

| Picture | Requirement |
|---|---|
| `icon.png` | PNG, square, at least 512 px, **1024 x 1024 recommended**. No transparency: the App Store refuses an icon with an alpha channel (a transparent icon is flattened onto the background colour). Do not add rounded corners or a shadow: the system masks it |
| `icon_foreground.png` | PNG, square (1024 px recommended, at least 432), **transparent background**. Android masks the layer to a circle / squircle: keep all artwork inside the centre circle of about 61 % of the width (626 of 1024 px; Android's safe zone is 66 of the layer's 108 dp), otherwise it is cut off |
| `splash.png` | PNG with transparent background, **1152 x 1152 px**, artwork inside the centre circle of 768 px (Android 12 crops the logo to that circle) |
| `splash_dark.png` | Same, for dark mode (optional; the light logo is used when you do not pass it) |
| colours | `#rrggbb` |

JPG and WebP are not accepted: export PNG.

### Google Play and App Store reminders

* **The package id is forever.** Once an app is published on Google Play its `applicationId` can never change. Pick it before the
  first upload, and never use `com.example...` (Google Play refuses it).
* Release builds are signed with the debug key unless `android/key.properties` exists: create your upload key first (see
  "Release builds & security"). The tool reminds you when the file is missing.
* **Push notifications:** `google-services.json` must contain an Android app with exactly your package id, and
  `GoogleService-Info.plist` an iOS app with your bundle id (see "Push notifications").
* **Google Sign-In / deep links:** the OAuth client ids are tied to the package id / bundle id: create them for your ids.
* **iOS:** register the bundle id in your Apple Developer account. Open `ios/Runner.xcworkspace`, select the Runner target, Signing &
  Capabilities, and choose your own team; the team value stored in the project, if any, is not yours and has no effect once you pick yours.
* Store listings need their own artwork that is not part of the app: Google Play wants a 512 x 512 icon and a 1024 x 500 feature
  graphic (uploaded in the Play Console); the App Store takes its 1024 x 1024 icon from the build and wants screenshots.
* Keep the name short: stores and launchers truncate long names (about 12 characters show under an icon).
* Use artwork you own or are licensed to use: no third-party logos or trademarks.

### The build server

A build server can use the same tool: for each build it takes this app, runs `tool/brand.dart` with the saved build settings of an
app, then runs the matching `flutter build` command (the one the tool prints). The field names below are those of the **Build app** screen
of the AppCanvas for Odoo module (AppCanvas > Build app), which sends them to the Taqnix build server; the tool does not depend on that screen.
Mapping of the build settings to the tool:

| Build app field | `tool/brand.dart` argument |
|---|---|
| Name (`name`) | `--name` (the screen allows 60 characters, the app 30: the server shortens or rejects) |
| Package name (`package_name`) | `--id` (the same rules as the screen; the server may add `--ios-id`) |
| Site address (`site_url`) | `--site-url` and the `SITE_URL` define |
| Icon (`icon_file`, square PNG, at least 512 px) | `--icon` |
| Splash (`splash_file`) | `--splash` (PNG only: convert a JPG / WebP first) |
| Splash background colour (`splash_background_color`) | `--color` |
| Logo (`logo_file`, "Loading logo") | none: the in-app loading logo comes from the release (`app.logo`) after the engine starts. If the record has no splash image the server may pass the logo, converted to PNG, as `--splash` |
| Build type (`build_type`) | `flutter build apk --release` (`apk`) or `flutter build appbundle --release` (`appbundle`) from the printed commands |
| `google-services.json` | copied to `android/app/google-services.json` before the build (it must match `--id`) |
| API keys / secrets, Maps key, Facebook values, contact data | not brand settings: the tool ignores them and never reads or prints secrets |

There is no field for a dark splash colour / logo or for a separate adaptive foreground: the server can pass `--color-dark`,
`--splash-dark` and `--icon-foreground` when it has them (without a foreground it derives one from the icon).

## Tests

```
flutter analyze              # must report "No issues found!" (infos included)
flutter test                 # unit + widget tests (no network, no Firebase)
flutter test test_live       # LIVE: real HTTP against the local Odoo dev site (tag `live`; it must be running: curl http://localhost:8071/appcanvas/v1/bootstrap)
flutter test test/tool       # tool/brand.dart: arguments, validation, PNG checks, YAML rewrite, build commands, full run on a temp project
```

`test_live/` exercises the real core implementations (registration, login, refresh rotation and reuse detection, guest and
member carts, coupon SAVE10, shipping rates, COD/bank-transfer checkout with Idempotency-Key replay, orders, wishlist merge,
addresses, devices, events, content). It creates unique `@example.com` accounts and test orders on the throwaway site, so run it
only against a throwaway Odoo database. It expects dev data (coupon SAVE10, `cod` and `bacs` enabled, a US shipping zone, a page
`sample-page`) and three product ids that you set with `--dart-define=LIVE_SIMPLE_PRODUCT=…`, `LIVE_OTHER_PRODUCT=…` and
`LIVE_VARIABLE_PRODUCT=…` (`product.template` ids). **Verified once:** the 5 live tests passed on 2026-12-06 against a local Odoo dev site; they have not been run against any other Odoo setup.
`test/fixtures/*.json` pin the model parsing. They were written by hand to the Odoo conventions (opaque attribute slugs `a1` / `v24`, Odoo-style URLs): they are not captured from an Odoo site.

## Simulator walkthroughs and screenshots

The integration tests drive the real app against the Odoo dev site (`SITE_URL`, default `http://localhost:8071`) and print `E2E-SHOT:<name>` at every state;
`tool/e2e/capture.sh` saves a simulator screenshot for each marker (and switches the phone's appearance on
`E2E-APPEARANCE:dark|light`). Keep the output under `build/` (never committed).

```
UDID=<simulator-udid>                            # `xcrun simctl list devices booted`
tool/e2e/capture.sh $UDID build/shots/walk                                              # sim_e2e_test.dart: storefront walk
tool/e2e/capture.sh $UDID build/shots/catalog  integration_test/catalog_qa_test.dart    # home, categories, product, wishlist, search, filters
tool/e2e/capture.sh $UDID build/shots/commerce integration_test/commerce_qa_test.dart   # cart, coupons, checkout, auth, account, orders
tool/e2e/capture.sh $UDID build/shots/variants integration_test/variants_qa_test.dart   # Arabic/RTL, dark, text scale 1.5, tablet width
# offline cold start: run any walkthrough online first, then point the app at a closed port
tool/e2e/capture.sh $UDID build/shots/offline  integration_test/offline_qa_test.dart --dart-define=SITE_URL=http://localhost:9
```

Each run ends with `E2E-MISSING-COUNT:n` (targets it could not find): look at the PNGs, not only at the exit code. The
commerce walk places guest/shopper orders and edits the test shopper's addresses on the throwaway Odoo database. The walkthroughs
were written against generic test data (product names, a category tree, a test shopper): **not verified** against Odoo data. Data lists keep
their last good result on disk (`appcanvas/data_cache.json`, ≤ 2 MB, LRU) for the offline start.

## Icons (Material + Fluent)

The release's `theme.iconSet` (`material` default, `fluent`) chooses the icon style of the whole app; designed screens, the
navigation, the app bar and the app's own screens (cart, checkout, account, search…) all go through `lib/engine/icons.dart` /
`lib/engine/app_icons.dart` (rules: docs/ICONS.md, docs/ENGINE.md §14). Names: `shopping_cart` (Material), `fluent_cart`,
`fluent_cart_filled` (Fluent).

```
dart run tool/build_icons.dart            # lib/engine/icons.g.dart: Material names -> Icons.x           (from schema/icons.json)
dart run tool/build_fluent_icons.dart     # lib/engine/icons.fluent.g.dart: Fluent glyphs + Material->Fluent map
                                          #   (from schema/icons.fluent.json + schema/icon-map.json, verified against the pub package)
tool/e2e/capture.sh $UDID build/icon_shots/fluent integration_test/icons_fluent_test.dart      # simulator walk with iconSet fluent
tool/e2e/capture.sh $UDID build/icon_shots/material integration_test/icons_fluent_test.dart --dart-define=ICON_SET=material
```

Release size: the Fluent fonts are tree-shaken to the glyphs `kFluentIconMap` references (all 5,375 designer-selectable glyphs: 2,715 icons, of which 2,668 have a regular and 2,707 a filled glyph):
about +1.3 MB of fonts, +0.85 MB on an arm64 release APK.

**Credits:** icons by [Fluent UI System Icons](https://github.com/microsoft/fluentui-system-icons) (`fluentui_system_icons` 1.1.273),
MIT licence, Copyright (c) Microsoft Corporation. The package ships its LICENSE; Flutter adds it to the app's licence registry
(`LicenseRegistry`, shown by `showLicensePage`), so it is part of every build. Material Icons: Apache 2.0, Google.

## Core layer (lib/core)

| Path | What |
|---|---|
| `core/api/api_client.dart` | `DioApiClient` (headers, cart token rotation, serialized refresh, retries, error mapping) |
| `core/api/session.dart`, `storage.dart` | device id, token pair (Keychain/Keystore, memory fallback), cart token (prefs) |
| `core/impl/repositories_impl.dart` | Catalog / Checkout / Orders / Account repositories |
| `core/impl/session_api.dart`, `analytics.dart` | auth/cart/wishlist/devices REST wrappers; batched analytics |
| `core/push/` | `PushService` (FCM, optional), `PushBannerHost` (in-app banner) |
| `core/providers.dart` | Riverpod wiring + Auth/Cart/Wishlist/RecentlyViewed controllers |

Boot: `await container.read(coreReadyProvider.future)` loads the session, restores the signed-in user and starts push.
The engine overrides `releaseConfigProvider` with the bootstrap JSON, listens to `pushLinkStreamProvider` (deep links from
notification taps) and wraps the app with `PushBannerHost` (`MaterialApp.builder`).

## Push notifications (Firebase Cloud Messaging)

Firebase is **optional**: without the config files below the app runs normally and push is a silent no-op (the device is still
registered with `POST /me/devices`, without a token). To enable push:

1. Create a Firebase project and add an iOS app (bundle id of this build) and an Android app (`applicationId`, default
   `com.taqnix.appcanvas_app`, set with `--dart-define=APP_ID=...`, see "Branding your app").
2. In the AppCanvas settings of your Odoo site, paste the Firebase **service account JSON** (used by the addon to send;
   where exactly the Odoo addon keeps it is not covered by this app and not verified here).

### iOS
1. Download `GoogleService-Info.plist` and add it to `ios/Runner/` **through Xcode** (Runner target, "Copy items if needed").
2. Xcode → Runner target → *Signing & Capabilities*: add **Push Notifications** and **Background Modes → Remote notifications**.
3. Apple Developer → Keys: create an **APNs auth key** (.p8) and upload it in Firebase → Project settings → Cloud Messaging
   (Key ID + Team ID). Push does not work on the iOS simulator for FCM tokens; use a device.
4. `cd ios && pod install`.

### Android
1. Download `google-services.json` to `android/app/`.
2. Apply the Google services Gradle plugin:
   * `android/settings.gradle.kts` → `plugins { … id("com.google.gms.google-services") version "4.4.2" apply false }`
   * `android/app/build.gradle.kts` → `plugins { … id("com.google.gms.google-services") }`
3. The notification channel `appcanvas_default` is created in `MainActivity.kt` and declared as FCM's default channel in
   `AndroidManifest.xml`. Android 13+ asks for the notification permission according to the release policy.

### Behaviour
* Every install subscribes to the topic `all` (broadcast campaigns) and registers `{deviceId, fcmToken, platform, locale, topics}`
  with `POST /me/devices`; again on token refresh, login and logout (a sign-in upgrades the guest device row to the user).
* Permission prompt: release `features.pushPrompt` = `launch` (engine calls `pushServiceProvider.requestPermissionIfNeeded()` at
  start), `afterFirstOrder` (commerce calls `requestPermissionIfNeeded(trigger: 'order')` after an order), `never`. Asked once.
* Foreground messages show the in-app banner; taps (banner, background, cold start) emit `DeepLink.parse(data.link)`.
* The settings toggle unsubscribes from `all`, deletes the FCM token and clears it on the server (`fcmToken: ""`).

## Social sign-in

Shown only when the `auth.form` `providers` prop AND the release (`auth.providers`, `auth.clientIds`) allow it.
* Google (google_sign_in 7): iOS needs `GIDClientID` + the reversed client id URL scheme in `ios/Runner/Info.plist`; Android uses
  the web client id from `google-services.json`. Overrides: `--dart-define=GOOGLE_IOS_CLIENT_ID=…`,
  `--dart-define=GOOGLE_SERVER_CLIENT_ID=…`. Every client id must also be listed in the addon's social settings.
* Apple (iOS only): add the **Sign in with Apple** capability in Xcode and set the Services/App id in the addon settings.
* Facebook is not built in (no SDK in this app).
A missing native configuration shows "This sign-in method is not available on this device" instead of crashing.
