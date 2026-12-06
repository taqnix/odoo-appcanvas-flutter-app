# Flutter app: structure and conventions

Project: `app/` (package `appcanvas_app`, Flutter 3.41 / Dart 3.11, iOS + Android). It is a RENDERER: no hard-coded screens.
Read first: docs/ENGINE.md (semantics), docs/SPEC.md §2/§3/§6/§6.1 (formats, REST shapes), docs/ARCHITECTURE.md, docs/ODOO_CONTRACT.md (the Odoo decisions).
Shared foundation (change it only additively, so that the four code areas below keep working):
`lib/core/json.dart` · `lib/core/models/*` (typed API models, parse defensively) · `lib/core/repositories.dart` + `lib/core/providers.dart`
(interfaces/providers the UI codes against) · `lib/core/strings.dart` (`tr()` for the app's own fixed strings, en + ar) ·
`lib/engine/contracts.dart` (`Node`, `NodeContext`, `NodeRegistry`, `ScreenNavigator`, `TokenSet`, `showToast`) · `lib/app/config.dart` · `lib/app/blocks.dart`.

## Code areas (each area has its own paths)
| Area | Paths | Registry components it renders |
|---|---|---|
| ENGINE | `lib/engine/**` (`contracts.dart` holds the shared interfaces), `lib/app/**` (except config.dart/blocks.dart), `lib/main.dart`, `tool/`, `test/engine/**` | region, column, row, stack, grid, scroller, carousel, tabs, tab.panel, accordion, accordion.item, section, spacer, divider, data.scope, experiment, experiment.variant, text, richtext, image, icon, button, chip, badge, video, lottie, webview, countdown, progress, rating.stars, banner, banner.slider, promo.grid, announcement, search.bar, coupon.banner, social.links, product.list, category.list, review.list, post.list, menu.list |
| CORE | `lib/core/**` (impl in `lib/core/impl/**`, `lib/core/api/**`), `lib/features/account/**`, `test/core/**`, `test/account/**` | account.header, auth.form, profile.form, address.book, notifications.list, settings.list |
| CATALOG | `lib/features/catalog/**`, `test/catalog/**` | product.card, category.tile, category.header, product.gallery, product.title, product.price, product.rating, product.badges, product.shortDescription, product.variations, product.quantity, product.addToCart, product.wishlist, product.share, product.description, product.attributes, product.reviews, product.stock, product.meta, catalog.browser |
| COMMERCE | `lib/features/commerce/**`, `test/commerce/**` | cart.items, cart.coupon, cart.shipping, cart.totals, cart.checkoutButton, checkout.flow, checkout.summary, order.success, order.list, order.detail |
Each area exposes `registerXxxBlocks(NodeRegistry)` in its `register.dart` (`lib/app/blocks.dart` calls all four).

## Conventions for blocks and code
* Riverpod 2.6 classic `Notifier`/`AsyncNotifier`/`Provider`/`FutureProvider.family` — NO code generation, no StateNotifier. Immutable models, `const` constructors.
* A block is `Widget Function(BuildContext, NodeContext n)`; read props ONLY through `n` (tokens/expressions/L10n/tablet overrides are resolved there); return `n.styled(widget)` as the outermost widget;
  colours/spacing/radius/text styles from `context.tokens` (never hard-code colours); logical start/end (`EdgeInsetsDirectional`, `AlignmentDirectional`) so RTL works; actions via `n.run(action)`; navigation outside nodes via `context.nav`.
* Cross-area calls go through `lib/core/providers.dart` / `repositories.dart` (e.g. add to cart = `ref.read(cartProvider.notifier).add(...)`) — never import another area's internals.
* The app's own fixed strings go through `tr(context, table, key)` with en + ar entries; a block that fails must degrade (empty/skeleton/error row with retry), never throw.
* Money: show the server `formatted` strings (`Money.fCurrent`, `Cart.totals.f('total')`); never format minor units yourself unless no string exists (`CurrencyInfo.format`).
* Images: `CachedNetworkImage` with `Img.best(width)`, fixed aspect from `Img.aspect()` to avoid layout jumps, shimmer/placeholder colour from tokens.
* Accessibility: `Semantics` labels on icon-only buttons, 44 dp minimum tap targets, text scaling must not overflow (use Flexible/ellipsis).
* Quality gates: `flutter analyze` clean (zero infos too), `flutter test` green, tests of an area in `test/<area>/`, no `print` (use `debugPrint` behind kDebugMode), no TODO placeholders.
* Backend for development: any Odoo 20 site that runs the addon `taqnix_appcanvas`, a local one is fine (`dev/odoo.sh`, `docs/DEVELOPMENT.md`). Check it with `curl <site>/appcanvas/v1/bootstrap` (HTTP 200 and JSON) and pass its address as `--dart-define=SITE_URL=...`; the app appends `REST_BASE` (default `/appcanvas/v1`). The live tests in `test_live/` expect a throwaway Odoo database on `http://localhost:8071` with dev data
  (the coupon SAVE10, cash on delivery and bank transfer enabled, a US shipping zone, a page `sample-page`, product ids set with `--dart-define=LIVE_SIMPLE_PRODUCT / LIVE_OTHER_PRODUCT / LIVE_VARIABLE_PRODUCT`); they register accounts with unique `@example.com` addresses and place test orders, so run them only against a throwaway database, never a real shop (`docs/TESTING.md`).
* iOS simulator and Android emulator: the iOS simulator reaches the Mac at `localhost`; an Android emulator reaches it at `10.0.2.2` (`--dart-define=SITE_URL=http://10.0.2.2:8071`), a real Android phone through `adb reverse tcp:8071 tcp:8071`. Odoo chooses the website by the host name of the request, so use the host name that website answers to. `tool/e2e/capture.sh` takes the simulator's id as its first argument.

## White-label branding and the build server (name, package id, icon, splash)

User guide with every option and the image rules: `app/README.md`, section "Branding your app: name,
package id, icon and splash". This section describes what the tool and the Android and iOS projects expect of each other.

### Files
| Path | Role |
|---|---|
| `app/tool/brand.dart` | the one-command tool (pure Dart, `dart:io` only); its pure parts are tested in `app/test/tool/brand_test.dart` |
| `app/assets/branding/{icon,icon_foreground,splash,splash_dark}.png` | SOURCE pictures (placeholder brand: original artwork, neutral blue); not bundled into the app |
| `app/flutter_launcher_icons.yaml`, `app/flutter_native_splash.yaml` | generator settings; only their colour lines are machine-edited (comments stay) |
| `app/ios/Flutter/AppBrand.xcconfig` | iOS `APP_DISPLAY_NAME` and `APP_BUNDLE_ID` (included by `Debug.xcconfig` / `Release.xcconfig`; `Info.plist` and `PRODUCT_BUNDLE_IDENTIFIER` use them) |
| `app/android/app/build.gradle.kts` | reads the `APP_NAME`, `APP_ID`, `APP_SCHEME` dart-defines (validated, invalid = default) |
| generated, never hand-edited | `android/app/src/main/res/{mipmap-*,drawable-*,values*/styles.xml,values/colors.xml}`, `ios/Runner/Assets.xcassets/{AppIcon.appiconset,LaunchImage.imageset,LaunchBackground.imageset}`, `ios/Runner/Base.lproj/LaunchScreen.storyboard` |

### Build-time values
| Value | Android | iOS | Default (a build without it is unchanged) |
|---|---|---|---|
| `SITE_URL` | define (`AppConfig.siteUrl`) | same | `http://localhost:8071` |
| `REST_BASE` | define (`AppConfig.restBase`): the path appended to `SITE_URL`; change it only behind a proxy prefix | same | `/appcanvas/v1` |
| `ALLOW_INSECURE_HTTP` | define: a release build refuses a non-https `SITE_URL` unless it is `true` | same | off |
| `APP_SCHEME` | define (Dart + manifest placeholder `appScheme`) | define + `ios/Flutter/AppScheme.xcconfig` | `appcanvas` |
| `APP_NAME` | define, manifest placeholder `appName` (`android:label="${appName}"`); 1-30 chars, none of `< > " ' & $ \ //`, the backtick, control chars, leading `@ ?` | `APP_DISPLAY_NAME` in `AppBrand.xcconfig` | Android `appcanvas_app`, iOS `Appcanvas App` |
| `APP_ID` | define, the Android `applicationId` only; regex `^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$`. `namespace` and the Kotlin package stay `com.taqnix.appcanvas_app` | `APP_BUNDLE_ID` in `AppBrand.xcconfig` (letters, digits, hyphens, dots) | Android `com.taqnix.appcanvas_app`, iOS `com.taqnix.appcanvasApp` |

iOS never reads the `APP_NAME` / `APP_ID` defines (Xcode has no access to them): `tool/brand.dart` writes `AppBrand.xcconfig`.
Rules for changes: a build without the new defines must behave exactly as before (check `aapt2 dump badging` of a plain
`flutter build apk --debug` and `xcodebuild -project ios/Runner.xcodeproj -scheme Runner -showBuildSettings`); the Android manifest keeps
its intent filters, `appScheme` placeholder, backup rules, network security config and the FCM channel meta-data.

### Native splash versus in-app splash
The native splash (`flutter_native_splash.yaml`) is static: the OS draws it during the cold start, before the first Flutter frame, and
the designer cannot change it. The in-app splash / logo is the release's `app.splash` / `app.logo` (docs/ENGINE.md), drawn by the
app once the engine runs, and it follows every publish. Brand both with the same colour and logo.

### How a build server fits
There is no "Build app" screen in the Odoo edition (the original product had one for its own build server). A build server, or a CI job, can still run the tool with saved settings. Per build (pass arguments as an argv array, never through a shell string):
```
cd app && flutter pub get
dart run tool/brand.dart --name <name> --id <package> --site-url <https url> --icon <icon.png> [--splash <splash.png>] --color <#rrggbb>
flutter build apk --release | flutter build appbundle --release   # + --dart-define=SITE_URL / APP_NAME / APP_ID / APP_SCHEME
```
`tool/brand.dart` prints these commands for humans; a server should build the same `--dart-define` list itself from the saved values.
Exit codes: `0` done, `1` a generator failed, `2` invalid request (stderr: one `Error: ...` line per problem, nothing was changed).
`--dry-run` validates without writing; `--skip-generate` skips the two generators.

| Build setting | Argument / action |
|---|---|
| name (the app allows 1 to 30 characters) | `--name` |
| package name | `--id` (optional `--ios-id`) |
| site address | `--site-url` and the `SITE_URL` define |
| icon (square PNG, at least 512 px) | `--icon` |
| splash image (PNG only: convert first) | `--splash` |
| splash background colour (`#rrggbb`) | `--color` (also the adaptive-icon background) |
| loading logo | no native counterpart: shown by the app from the release (`app.logo`) after start; if there is no splash image the server may pass the logo, converted to PNG, as `--splash` |
| build type (`apk` / `appbundle`) | `flutter build apk --release` / `flutter build appbundle --release` |
| `google-services.json` | copy to `android/app/google-services.json` (package must equal `--id`) |
| keys and secrets, contact data | not brand settings; the tool never reads or prints secrets |

Without `--icon-foreground` the Android adaptive foreground is derived from `--icon` (inset 16 %); `--splash-dark`, `--color-dark` default
to the light values. Release signing stays outside the tool: the server provides `android/key.properties` from its own secret store. The iOS project carries the original developer's Apple team id (`DEVELOPMENT_TEAM` in `ios/Runner.xcodeproj/project.pbxproj`); choose your own team in Xcode before you sign.
