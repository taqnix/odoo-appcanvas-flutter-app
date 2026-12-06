# AppCanvas Flutter Engine — implementation contract

The Flutter app is a **renderer**. It owns no screen layouts: it downloads the compiled release (docs/SPEC.md §3) and
turns nodes into widgets. This file defines exactly what the engine must do so that what the designer shows (its JS reference
renderer) is what the phone shows. The designer's behaviour is the reference; when they differ, the designer is fixed or this
file is amended — never the app silently.

## 1. App boot (stale-while-revalidate)

1. Read the cached release from disk (`release.json` + ETag) → build the router and render **immediately** (no splash wait beyond
   `app.splash.durationMs`). First install with no cache: show the splash and fetch `/bootstrap` (timeout 8 s, then retry screen).
2. In parallel `GET /bootstrap` with `If-None-Match`. `304` → nothing. `200` → write to disk, then **hot-swap on the next
   navigation** (never rebuild a screen the user is interacting with); `X-AC-Release` header on every API response triggers a refetch
   when the number is newer than the cached one.
3. Engine gate: `release.minEngine > kEngine` → keep rendering the cached release and show a non-blocking "Update the app" banner
   (store URL from `update.storeUrls`); `update.min[platform]` greater than the app version → blocking update screen;
   `maintenance.enabled` → maintenance screen with `message`.
4. Preview mode: the designer's QR code carries `<scheme>://preview?site=<url>&api=<rest>&token=<t>` (`<scheme>` = the build's `APP_SCHEME` = the addon setting `app_scheme` (AppCanvas > Settings), default `appcanvas`; the phone's camera or a tap on the link hands it to the app, which has no scanner of its own). A preview link is **always confirmed** by the user ("Preview unpublished design from <host>?", Cancel is the default) and is **never accepted from a push notification**.
   In **release builds the `site` origin must equal the app's own `SITE_URL`**; debug/profile builds also accept https or localhost. An accepted session stays in memory only (never persisted) and sends `X-AC-Preview: <t>` on bootstrap/screens,
   polls `GET /preview/poll?since=<rev>` every 2 s and hot-reloads the current screen; a visible "Preview" ribbon allows exiting. A preview origin that is not the app's own store may be asked ONLY for `GET /bootstrap`, `/screens/*` and
   `/preview/poll` — every other request (auth, cart, checkout, account, devices, events) always goes to the real store, no bearer/cart/device header ever reaches the foreign host, and its 401/403 never affect the session.
   Responses fetched under a preview (or from another origin) are never written to the disk cache.

## 2. Folder layout (lib/)

```
core/        api client (dio, interceptors: auth, cart token, lang, device, release header, 401 refresh-once), secure storage, prefs, logger
engine/      release_store, node.dart (immutable model), registry (type -> builder), style/, expr/, conditions/, actions/, data/ (batch loader + cache),
             render/ (layout, content, marketing, commerce, product, system), theme/ (tokens -> ThemeData), l10n, icons (name -> IconData generated from schema/icons.json)
features/    system blocks: cart, checkout, auth, account, orders, wishlist, notifications, search/catalog, reviews
app/         router (go_router: slug routes from release.screens + modal routes), bootstrap, deep links, push
```
State: Riverpod. Immutable models (freezed or hand-written). Images: cached_network_image with size variants. No code generation at runtime.

## 3. Node → widget mapping (layout semantics)

Every node is wrapped by `StyleBox(style, child)` in this order, outermost first:
`margin → alignSelf/flex (Expanded/Flexible/Align/Positioned) → SizedBox/ConstrainedBox (width,height,min/max, aspectRatio) →
Opacity (the whole box: background, border and shadow included, like CSS `opacity`) → DecoratedBox (background fill, border, radius, shadow) → ClipRRect if clip or radius+image → padding → child`.
* `width:"fill"`: inside a `row` ⇒ `Expanded`; inside a `column` (cross axis) ⇒ `double.infinity` width; `"auto"` ⇒ intrinsic; `"50%"` ⇒ `FractionallySizedBox`
  (inside unbounded axes treated as `auto`). `flex:n>0` inside row/column ⇒ `Expanded(flex:n)`.
* `column` ⇒ `Column(mainAxisSize: min, spacing via gap)`, `row` ⇒ `Row` (or `Wrap` when `wrap`), `stack` ⇒ `Stack(alignment)`, children with `style.inset`
  ⇒ `PositionedDirectional`, `grid` ⇒ non-scrolling grid (`SliverGrid` inside the screen's CustomScrollView when it is a direct body child, else a `Wrap`-based fixed grid with
  `cellAspectRatio`), `scroller` ⇒ horizontal `ListView` (snap via `PageScrollPhysics`-like physics, `itemWidth` ⇒ fixed width), `carousel` ⇒ `PageView` with indicator + autoplay timer,
  `tabs` ⇒ `DefaultTabController` + non-scrolling TabBarView sized to the active panel, `accordion` ⇒ `ExpansionTile`s.
* Spacing sides are **logical**: `start/end` ⇒ `EdgeInsetsDirectional`. `radius` object corners tl/tr/br/bl are logical too (tl = top-start …) ⇒ `BorderRadiusDirectional`.
* Screen body = `CustomScrollView` (slivers) when `screen.scroll == 'vertical'` with `RefreshIndicator` if `pullToRefresh`; `regions.bottom` ⇒ `bottomNavigationBar`-like sticky bar above the safe area; `regions.floating` ⇒ `Stack` overlay.
* Unknown `type` ⇒ render `SizedBox.shrink()` and log once to analytics (`engine_unknown_type`). Unknown props are ignored. A builder that throws is caught by an `ErrorBoundary` widget per node
  (shrink + log) — a bad block must never crash a screen.
* `visible` conditions are evaluated on build with the live context and re-evaluated when their inputs change (user, cart count, locale, time ticks every 30 s only if a `time.*` var is used).

## 4. Theme, tokens, typography, i18n, RTL

* `theme.colors.{light,dark}` → `ColorScheme` + a `TokenTheme` extension; `"$primary"`-style references resolve at build via the active mode; hex with alpha `#RRGGBBAA`.
* Spacing tokens (`"$md"`), radius tokens (`"$lg"`) resolve per property context; plain numbers are logical px.
* Typography: scale entries → `TextStyle`; `fontFamily` loaded with the `google_fonts` package (allow-listed families; fallback to system font offline). `text.variant` picks the scale entry; `weight`/`italic`/… override.
* Dark mode policy from `features.darkMode` (`system|light|dark|user`; `user` = switch in settings, persisted).
* L10n: a prop value can be a string or a `{lang:text}` map; resolution order = active language → default language → first entry. `{{t.key}}` reads `i18n[locale][key]`. `languages.supported[].rtl` decides `Directionality`.
* Numbers/dates are formatted with `intl` using the active locale; money uses server `formatted` strings first, the `money` filter (currency descriptor from bootstrap) only for raw values.

## 5. Expressions (`{{ path | filter:arg }}`)

Grammar: `{{` ws path (ws `|` ws filter (`:` arg (`:` arg)*)? )* ws `}}` — filter arguments are separated by `:` (e.g. `plural:'# item':'# items'`, `date:'DD/MM/YYYY'`); a `:` inside a quoted argument is literal. `path` = identifier (`.` identifier | `[` integer `]`)*. Args are quoted strings (`'…'` or `"…"`), numbers or bare words.
Evaluation never throws: a missing segment yields `null` → renders as `""`. A string that is exactly one expression keeps the raw value type (number/bool/object) so `{{item.id}}` can feed numeric action params;
mixed text is stringified (`null` → `""`, numbers as plain, booleans `true/false`). Scope chain (innermost first): repeater `item`/`index`, `data.scope` aliases, screen `params`, screen-kind variables
(`product`, `category`, `order`), globals (`user`, `cart`, `app`, `device`, `store`, `vars`, `t`, `flags`). Filters: see `registry.expressions.filters`; semantics are pinned by the shared fixture
`designer/tests/fixtures/expr.json` — the Dart test suite MUST run every fixture case.

## 6. Conditions

`{all:[…]}`, `{any:[…]}`, `{not:c}`, `{var,op,value}`. Missing variable ⇒ falsy for every op except `empty`/`falsy`/`neq`/`nin` (these are true on missing). `between` takes `[from,to]` and works on numbers and ISO
datetimes (inclusive). `contains` works on strings and lists. Versions compare semver-wise when the variable type is `version`. Unknown ops/vars ⇒ condition evaluates false and logs once.

## 7. Actions

`ActionRunner.run(Action, ctx)`; `when` is checked first; unknown type ⇒ no-op + log. Navigation uses go_router with slug routes; `modal` pushes the screen as a full-height bottom sheet; `requireAuth` runs `then` after login completes
(and returns to the originating screen). `addToCart` calls `POST /cart/items`, updates the cart provider, fires haptic + toast, optional `openCart`. `buyNow` = add then open checkout. `toggleWishlist` is optimistic and rolls back on error;
guests keep ids locally and merge on login. `openUrl` allows only the schemes in SPEC §5. Every action fires analytics `tap` with `{screen,node,action}` (throttled).
**Bound URLs must be re-checked at runtime.** The server only accepts a URL with `{{bindings}}` when it starts with a literal allowed
scheme or is exactly one `{{…}}` expression (`unsafe_url_template` otherwise), so a value like `{{item.link}}` may resolve to anything
the data contains. After expression substitution the app MUST parse the resolved URL and allow only the SPEC §5 schemes (https, http,
tel, mailto, sms, whatsapp; images/video/lottie/webview: https/http only) before opening, loading or sharing it — this applies to
`openUrl`, `share`, webview, video, lottie, social links, image urls and every `url` prop; anything else is a no-op + log.
**Variant screens:** several screens can share a system kind (e.g. `product` and `product-sale` with `meta.variantOf:"product"`);
navigate to a variant by its slug with the same params as the system screen — its scope (product/category/order) comes from `kind`.

## 8. Data layer

At screen build the engine collects every `datasource` (props named in the registry as `datasource`/slots providing `item`) after expression-substituting query values, groups them by screen, and issues ONE `POST /data/batch`
(≤ 25 requests; more are chunked). Results cache in memory by `sha1(kind+query+page+lang+currency)` with TTL = `source.cacheSeconds` (default 60 s) and are shown stale-while-revalidate. Lists show `n` shimmer skeleton cards while loading
(card size from the slot template's measured first render or `itemWidth`). Pagination (`loadMore` button/infinite) requests the next `page` for that key only. `recent` sources resolve locally from the recently-viewed id list
(max 20) into an `ids` query. Offline: last cached result renders with an offline pill; add-to-cart is blocked with a toast. The last good result of every public data key is also persisted on disk (≤ 2 MB, least-recently-used eviction; per-user `wishlist` results are never persisted) and revalidated once per app session, so a cold start without network shows the previous lists (offline pill) instead of a retry row.

## 9. Native ("system") blocks

`cart.*`, `checkout.flow`, `order.success`, `account.header`, `auth.form`, `profile.form`, `address.book`, `order.list`, `order.detail`, `notifications.list`, `settings.list`, `catalog.browser`, `product.*` detail blocks and
`product.card`/`category.tile` are implemented in Dart (features/) with the props from the registry; they honour the same style wrapper and tokens. A screen kind's `requiredOn` components are guaranteed present by the validator; if the
release is missing one (older release), the engine injects the default block at the end of the body so core flows never break.

## 10. A/B experiments

`experiment` picks one `experiment.variant` child: `bucket = fnv1a32(deviceId + ":" + key) % 100`; walk variants by cumulative `weight` (normalised to their sum). The choice is stable per device, persisted, and logged once per
session as `experiment_exposure {key, variant}`. The `goal` event (`tap` inside the variant, `add_to_cart`, `purchase`) is logged with `exp_key/exp_variant` for the admin report.

## 11. Analytics & push

Events batch locally (flush every 20 s, on background, on 20 queued) to `POST /events`. Push: FCM; on token refresh `POST /me/devices`; notification tap routes through `data.deepLink` (`appcanvas://product?id=…`, `…://order?id=…`, `…://screen?slug=…`). Universal links use `settings.deepLinkDomain`.

## 12. Quality gates for the app

`flutter analyze` clean; golden tests for every registry component against fixture nodes (light/dark, LTR/RTL, phone/tablet); a "renderer parity" test that feeds `designer/tests/fixtures/*.json` through the engine and snapshots widget-tree structure;
expression/condition fixtures shared with the designer; integration test booting from a cached release with the network off; release builds for Android (AAB) and iOS verified.

## 13. Server contract notes the app MUST follow (from the commerce module; details in SPEC §6.1)

* **Events:** `/events` accepts a fixed name list. A designer `track` action is sent as name `custom` with the real name in `props.event`.
* **Push topic:** every install subscribes to the FCM topic `all` (broadcasts go to it); device tokens are also registered with `POST /me/devices` (guests included, upgraded on login).
* **Deep links:** scheme `appcanvas://` (the addon setting `app_scheme`, which must match the build define `APP_SCHEME`; white-label builds change it). Form: `<scheme>://<route>?<query>`. Routes: `product?id=`, `category?id=`, `order?id=`, `screen?slug=<slug>` (further query values become screen parameters), `search?q=`, `cart`, `order-complete?order=&status=`, `preview?site=&token=`. A path form such as `appcanvas://screen/<slug>` is **not** understood (`app/lib/core/deep_link.dart`); the preview QR code and the designer's address hint use the configured scheme.
  The payment WebView must intercept `appcanvas://order-complete`, close, and then CONFIRM the payment with the server (`payStatus`) before showing order-success — the link itself is never trusted (any page in the WebView can forge it).
* **Cart token:** keep the `X-AC-Cart` response header value and send it on every request; the server rotates it. After login call `POST /cart/merge`.
* **Checkout:** `Idempotency-Key` header on `POST /checkout` (a retry within 10 min returns the same order and sets `Idempotent-Replayed`). The cart is emptied as soon as the order exists, including webview payments;
  an unpaid order stays payable later through `order.payUrl`. Field errors come as HTTP 422 with a map keyed by field name.
* **Gateways:** `cod` (Odoo's cash on delivery; pay on invoice when the store has no cash on delivery) and `bacs` (wire transfer) complete natively (`payment.type = none`); any other payment provider returns `payment.type = webview` with a single-use `url`: the pay bridge
  (`/appcanvas/v1/pay/<order>?t=`) puts the order into the web session and redirects to Odoo's own `/shop/payment` page, which needs the site to be reachable from the phone (https in a release build). `payment.statusUrl` is on the same origin as the API. `cheque` does not exist in Odoo (the app still has an icon for it).
* **Auth:** access token 15 min; on `401` refresh once with the rotating refresh token (reuse of an old refresh token revokes the whole family, so never retry a refresh in parallel — serialise it).
* **Not verified against live providers:** Google/Apple/Facebook sign-in (tested with local RSA keys + fixtures), FCM delivery (fake transport) and real payment gateways.

## 14. Icons (Material + Fluent, docs/ICONS.md)

The renderer resolves every icon name through `lib/engine/icons.dart`; the release's **`theme.iconSet`** (`"material"` default, `"fluent"`; absent,
wrong type or unknown value → `material`) decides how Material names are drawn. `AppTokens.iconSet` parses it, `buildThemeData` installs it as the
`IconSetExtension` theme extension, `iconSetOf(context)` reads it (so a hot-swapped release redraws every icon with the next theme frame).

`iconOf(name, {iconSet})` — `name` is trimmed, null / empty / non-string → `null`:
1. `fluent_<name>` / `fluent_<name>_filled` → that Fluent glyph (`kFluentIconMap`), in **either** set.
2. any other name is a Material name: `iconSet == "fluent"` and `kMaterialToFluent[name]` (exact, else without an `_outlined/_rounded/_sharp` suffix)
   exists → the Fluent twin; otherwise the Material glyph (`kIconMap`, suffixes ignored).
3. unknown names (also an unknown `fluent_*`, or a style the icon does not have, e.g. `fluent_flag_pride_filled`) draw the **help icon of the active set**:
   Material `help_outline`, Fluent `fluent_question_circle`. (Rule 1 of docs/ICONS.md says "a help icon"; the app picks the one of the active set so a
   Fluent app never shows a Material glyph. The designer canvas should do the same.)

RTL: nothing to do in the renderer. Material marks direction-dependent glyphs with `IconData.matchTextDirection` (arrow_back, chevron_right…) and `Icon` mirrors
them; the `fluentui_system_icons` package flags its own (`chevron_left/right`, `arrow_left/right`, …) the same way, so the Fluent twins mirror too. Never swap
left/right glyphs by hand on top of that (the two flips cancel; verified on the simulator in Arabic).

Who calls it: `NodeContext.icon()/iconOf()` (every block that reads an icon prop: `icon`, `button`, `chip`, `badge`, `menu.list`, banners…),
`context.designerIcon(name)` (navigation tabs/drawer, app bar actions) and `context.appIcon(AppIcons.x)` / `AppIcon(AppIcons.x)` for the app's own screens
(cart, checkout, account, catalog browser, sheets, status views, gates). Native screens never write `Icons.x` (a test scans `lib/` for it): every
glyph they use is an entry of `AppIcons` (`lib/engine/app_icons.dart`) = the exact Material glyph the app always drew (default look unchanged) + the Fluent
twin, resolved by the icon-map first (same glyph as a designed screen) and the entry's own `fluent` name second (Material icons outside the curated
list); brand marks (Apple, Google, TikTok, Telegram, Snapchat) have no Fluent twin and stay Material.

Generated files (never edit by hand; re-run after `schema/icons.json`, `schema/icons.fluent.json` or `schema/icon-map.json` change):
```
dart run tool/build_icons.dart            # lib/engine/icons.g.dart        kIconMap (456 Material names -> Icons.x)
dart run tool/build_fluent_icons.dart     # lib/engine/icons.fluent.g.dart kFluentIconMap (2,715 icons = 2,668 regular + 2,707 filled = 5,375 glyphs) + kMaterialToFluent (icon-map.json)
```
`build_fluent_icons.dart` checks every `FluentIcons.<name>_<size>_<style>` against the package source (existence, font family and codepoint =
`icons.fluent.json`), drops icon-map entries whose target is not a Fluent icon (listed on stdout) and exits non-zero when a glyph had to be skipped.
Both maps reference `const` icon constants (no raw codepoints), so Flutter's icon tree shaking keeps only the referenced glyphs of
`MaterialIcons` and of the package's `FluentSystemIcons-Regular/-Filled` fonts. The `fluentui_system_icons` package (MIT, Microsoft) ships its own
LICENSE, which Flutter adds to the app's licence registry automatically.

## 15. Quick-commerce blocks (docs/QUICKCOMMERCE.md)

Everything below is optional: a release without these props renders exactly as before (exceptions are listed at the end). Bad input never throws:
numbers are clamped, unknown enum values fall back to the default, malformed lists are ignored. Files: `render/edge_path.dart`, `render/particles.dart`,
`blocks/quick_commerce.dart` (particles, location.bar), `blocks/marketing.dart` (search.bar, promo.grid, announcement), `blocks/layout.dart` (tabs),
`app/navigation.dart` (bottom bar), `screen/screen_host.dart` + `screen/app_bar.dart` (edgeToEdge). Tests: `test/engine/{edge_path,particles,quick_commerce_blocks,edge_to_edge}_test.dart`,
`test/app/navigation_quick_commerce_test.dart`; simulator walkthrough: `integration_test/quick_commerce_test.dart` (run through `tool/e2e/capture.sh`, shots under `build/qc_shots`).

**`style.edge`** — `StyleBox` wraps the box in a `ClipPath` (`EdgeClipper`) between the opacity and the decoration, so fill, border, shadow and content are all
clipped (no shadow is drawn at all) while layout and hit testing follow the clip; the node's `radius` corners are kept (clip = edge region ∩ rounded rect).
`edgePath(Size, Edges, TextDirection)` is pure: the visible region is the intersection of one region per shaped side, built in the LTR frame and mirrored for RTL.
Boundary of a bottom edge at `x`: `y = h - r(x)`, `r` = how far the shape retracts (`d` = size, `s` = step, `u = 2·frac(x/s) - 1`, `q = √(1-u²)`):
scallop `d(1-q)` (invert `d·q`) · wave `d/2·(1 - sin 2πx/s)` (invert `1 + sin`) · zigzag `d·|1-2·frac(x/s)|` (invert `d` minus that) ·
curve `d(1-q)` with `u = 2x/w - 1` (invert `d·q`) · slant `d(1 - x/w)` (invert `d·x/w`) · notch: a disc of radius `size` centred on the middle of the side cut out.
Interpretation choices (the designer must match): the along-axis of `start`/`end` edges runs from the TOP of the box; `step` defaults are clamped to 4..160
too (wave 4·size at size 48 is 160); a wave starts on its centre line going outward; the last period is cropped at the box end.

**`particles`** — `ParticleField`: one `Ticker` drives a `ValueNotifier<double>` (seconds) the `CustomPainter` listens to (no widget rebuilds, a `RepaintBoundary`,
`ClipRect`, `IgnorePointer`, `ExcludeSemantics`); the painter reuses one `Paint` and one pose object (nothing allocated per particle per frame). The ticker belongs to the
widget's `TickerMode`: invisible tabs / routes covered by an opaque route stop it; with `MediaQuery.disableAnimations` no ticker starts and `t = 0` (a static scatter).
Layout is deterministic: `seed = fnv1a32(UTF-8 of the node id)`, generator `mulberry32(seed)`; per particle, in this order and whatever the effect: x0, phase,
speed (`0.6 + 0.8r`), size (`baseSize·(0.6 + 0.8r)`), sway amplitude (`4 + 10r`), sway frequency (`0.5 + r`), rotation phase (`2π·r`), rotation speed (`1.5 + 3r`), colour index (`⌊5r⌋`).
Test vectors: `fnv1a32("snow") = 2223183858`, `fnv1a32("hero-particles") = 2108872967`; `mulberry32(fnv1a32("hero-particles"))` yields 0.4406357680, 0.9400820895, 0.4503959313, 0.5170138846;
`mulberry32(12345)` yields 0.9797282678, 0.3067522645, 0.4842054215. Prop clamps: `density` 5..80 (exactly that many), `size` 2..24, `speed` 0.3..3, `color` default white.
Sizing: inside a `stack` without `width`/`height`/`aspectRatio`/`inset` the builder injects `inset: 0` on all four sides (fills the stack and does not size it);
elsewhere an unbounded axis falls back to 160 × 120, so it can never fail with unbounded constraints.

**`search.bar`** — `placeholders` (≤ 8, empty texts dropped; text is translatable / bindable): ≥ 2 hints rotate through `RotatingHint` every `rotateSeconds` (1..10, default 3; the timer only runs
while the bar is on stage: `TickerMode` + top route), 250 ms `AnimatedSwitcher` (slide: the old hint leaves upwards, the new one rises from below; fade: cross-fade; reduce motion: instant swap);
one hint is static, none shows `placeholder`. The block is a button that opens search (it takes no input, so there is no typed text to replace the hint); its semantics label stays the `placeholder`.
The props `voice` and `scan` are accepted but **not drawn** (no voice search or barcode scanner in this app): the registry marks them `hidden` so the designer does not offer them, and a stored `true` changes nothing.

**`tabs` / `tab.panel`** — `iconPosition: top` stacks icon over label (24 px icon, 8 px vertical padding); `indicatorThickness` 1..6 (default 2) is the underline's thickness; `showDivider: false` removes the line under
an `underline` bar (the other variants never had one); the selected tab shows `activeIcon` when set; the selected label is weight 700 (this is the one visible change for old releases: it was 600);
`badge` is a pill (10 px bold text, default colours `#FFFFFF` on `$sale`) on the top-end corner of the icon (icon on top) or of the label; scrollable bars keep their badges (the pill stays inside the tab's box vertically).

**`promo.grid`** — a tile with none of `subtitle`, `badge`, `background`, `textColor`, `titleAlign`, `images` keeps the classic look (cover image, bottom gradient, title bottom-start). Any of them switches the tile to the
quick-commerce anatomy: tile colour (else `surfaceAlt`) → `image` cover → pill (top, centred, 8 px from the edge; a long pill scales down to the tile) → title + subtitle block aligned by `titleAlign`
(it scales down to the room above the shelf; narrow tiles under 120 px use 8 px margins and a 14 px title) → `images` shelf (≤ 3, each `contain`ed, bottom-aligned, 55 % of the tile height tall, overlapping its neighbour by 12 % of its
width, centred; box width `min(tile width / (n - 0.12(n-1)), 0.55·tile height)`). The tile `textColor` wins over the grid's. `cellRadius` 0..48; absent keeps the theme's `md` radius (not 16).

**`announcement`** — `subtitle` is a second, smaller line (`caption`, max 2 lines) under the text (the marquee, when on, scrolls only the first line); the bar grows with it. `align` is `center` (default and for any unknown value) or `start`.
The marquee box now gets its height from an invisible one-line copy of the text (it used to fail with an infinite size inside a list and render nothing).

**`location.bar`** — Row: column (eyebrow `caption`, headline `displayMedium` in a scale-down `FittedBox`, address row with an optional caret) + ≤ 3 round buttons (44 px; circle fill `trailingBackground` or none for `plain`; the `badge`
is a `$sale` pill centred on the bottom edge of the circle). Icons go through `context.designerIcon`, buttons are semantics buttons (label + badge), actions run through `n.run` (`onAddress` on the address row, which is 36 px tall when tappable).

**Bottom bar** — `theme.components.bottomNav.radius` (0..48, tokens such as `pill` accepted, default 22) is the floating bar's corner radius. `navigation.trailingAction` is read from the current release at build time and drawn
in the same row as the floating bar (`Row[Expanded(bar), 12 px, button]`, so the bar shrinks by `size + 12`): size 40..72 (default 56), background `$primary`, icon colour `onPrimary` (readable colour on a custom background), elevation 8;
content: image (safe url) > icon > label; `visible` is evaluated against the global scope; the action runs through `ActionRunner` with a node id of `nav.trailingAction`. Nothing is drawn when the bar is not floating, or when there is nothing to show.

**`screen.edgeToEdge`** (`ScreenDef.edgeToEdge`, only the boolean `true`) — with an app bar `mode` of `hidden` the body is no longer wrapped in a `SafeArea`; with `transparent` the body already runs under the bar. The FIRST visible body child
gets the body's `MediaQuery` top padding added to its own `style.padding.top` (and to its tablet override), so its background still paints to the very top while its content starts below the status bar (`hidden`: the status bar height; `transparent`:
status bar + toolbar). An opaque app bar (`default`, `large`) covers the status bar, the body sees a top padding of 0 and the flag changes nothing. Status bar icons follow the first child's background (colour, or the first gradient stop; the theme
background when it has none) and flip to the page colour once that child has scrolled away (`hidden` mode; the transparent bar keeps its own scroll fade). Pull-to-refresh starts below the status bar.

Deviations from "no change for old releases": the selected in-page tab label is weight 700; the marquee of `announcement` now renders at all. Everything else keys on the new props being present.

## 16. Pinned blocks (docs/QUICKCOMMERCE.md §12)

`style.sticky` on any node and `tabs.stickyBar`. Everything is optional: a screen whose definition has neither (checked once per body, `nodeContainsSticky`) never creates a
controller, keeps the route's primary scroll controller and is built exactly as before; only the boolean `true` switches `style.sticky` on, `stickyBar` reads like every boolean
prop (`n.flag`). Files: `screen/pin_math.dart`, `screen/sticky.dart`, hooks in `render/node_view.dart`, `blocks/layout.dart` (tabs, scrollers, carousels), `blocks/lists.dart`
(`data.scope`), `screen/screen_host.dart`. Tests: `test/engine/{pin_math,sticky_blocks}_test.dart`; walkthrough shots `qc-15..qc-23` of `integration_test/quick_commerce_test.dart`.

**`computePinned(List<PinItem> items, double pinLine, {int max = 3}) -> List<Pinned>`** is pure (the designer's Preview mode has the same function). `PinItem{id, top, height, bottomLimit?}`
is the in-flow geometry in scroll-viewport coordinates (y = 0 at the viewport top), `Pinned{id, y, pushOffset}` the result (viewport coordinates). `items` is in DOCUMENT ORDER and only its first
`max` entries take part (so "first 3 win" counts every sticky item of the screen, pinned or not). An item is pinned while `top < pinLine` (exactly at the pin line it is still in flow) and
released when it is back; pinned items stack downwards (`y = pinLine + sum of the heights above`); with a `bottomLimit` (the end of the tabs) the item never extends below it:
`y = min(stacked, bottomLimit - height)`, `pushOffset` = the distance moved, the items after it follow it up; an item pushed out of sight completely (`pushOffset >= height`, i.e. the
region ended above the pin line) is dropped. NaN / infinite numbers and heights <= 0 are skipped.

**`StickyController`** (one per screen, owned by `ScreenHost`, created only for a screen with pinnable nodes) holds the body's `ScrollController` (passed to the `CustomScrollView` AND installed as
`PrimaryScrollController` above the Scaffold, so the iOS status-bar tap keeps scrolling the body), the registry of `StickyEntry`s and the `pinned` notifier. Registration: `StickyAnchor` (wrapped by
`NodeView` around the in-flow widget of a node with `style.sticky`) and the tabs block (a `tabs` with `stickyBar`) register a GlobalKey in `initState` and unregister in `dispose`. Each frame while
something is registered a post-frame callback re-measures the in-flow boxes (`RenderBox.localToGlobal(ancestor: viewport)` -> scroll-CONTENT coordinates: `contentTop = top + pixels`), so a layout change
(accordion, image load, tab switch) is followed; every scroll tick (`scroll` listener, one per screen) only does `top = contentTop - pixels` + `computePinned` and touches the `pinned` notifier when the set or a
position changed (no setState per tick otherwise, no render-tree work). Sliver items kept alive far outside the viewport are not laid out (their transform is NaN): the entry keeps its last position.
Document order = the pre-order index of the node id in the screen body (`stickyOrderOf`).

**Pin line** = the top padding of the body's `MediaQuery` at the scroll view: the status bar for an edge-to-edge screen with a hidden app bar (the pinned layer starts BELOW the status-bar strip of §15 and
the strip is drawn above it), status bar + toolbar for a transparent app bar, 0 where a SafeArea or an opaque app bar already moved the body down.

**Keep alive**: a body child that contains a pinnable node is wrapped in `StickyKeepAlive` (`AutomaticKeepAliveClientMixin`), otherwise the sliver would dispose a header that is scrolled far away and the
pinned copy would disappear. A pinnable node that was never built (a jump over it) is not pinned.

**The layer** (`StickyViewport`): `Stack[scroll view, layer]`, the layer clipped at the pin line, above the scroll content and below the app bar, the status-bar strip and the floating region. One slot per pinned
entry: `Positioned(top: y)` full width; a flat `Material` (the page colour is always underneath: `stickyBackground` -> else the node's own solid `background` with alpha > 0 -> else the page colour = screen
background, else body-region background, else theme background), a 1 px divider (theme border colour) over the last pixel row and the elevation-`sm` shadow (outside the box only) that fade in over 120 ms
(`kPinFade`); `ExcludeSemantics`, `RepaintBoundary`. On release the whole copy fades out in place over 120 ms, then goes. The content is laid out at the in-flow box's x and width (measured), so a node nested in a
padded column does not jump sideways when it pins; the bar itself is full width. Taps work on the copy (the in-flow node is scrolled away), the rest of the layer takes no hits. Slots are painted last-in-document first: an earlier pinned item is above a later one, so a tab
bar that is pushed up slides UNDER the search bar pinned above it. **In-flow node**: it keeps its layout space and its semantics, but while it is pinned `StyleBox` (`stickyId`, passed by `NodeContext.styled`)
wraps its box in `PinHide` (`Opacity` 0, `alwaysIncludeSemantics`): without it the part of the node that has scrolled above the pin line stays visible in the status-bar area of an edge-to-edge screen, right
above its own copy. (Contract §12 says "stays painted"; below an opaque app bar or a SafeArea that part is invisible anyway, so only the edge-to-edge / transparent-bar look differs.)

**The copy of a node** is the same `Node` rendered again through `NodeView` (`pinnedCopyNode`: style without `sticky`, `stickyBackground`, `background`, `edge`, `radius`, `clip`, `inset`, `shadow`, `flex`; the tablet
override too; margins, padding, border, opacity stay), inside `PinnedCopyMarker` + `LayoutParent(list)`: nothing in it registers and it takes none of the GlobalKeys of the in-flow node (`scrollTo` targets).
An edge-to-edge screen renders its first child with extra top padding; the copy is made from the original node (`derivedFrom`).

**Tabs**: `_TabsViewState` has ONE selection notifier read by the in-flow bar, the panel switcher and (with `stickyBar`) the pinned bar, which is `_bar(context)` drawn by the layer: tapping either changes the tab. The
pinned bar is shown while the in-flow BAR's top is above the pin line (for a tabs node with padding or margin that is the bar's top, not the node's) and the end of the tabs (bottom of bar + panel) is the push-off
limit. With `stickyBar` the selection lives in the controller (`selection(id)`), so the tabs inside a sticky node share it between the in-flow node and its pinned copy too. A node with `style.sticky` AND
`stickyBar` pins only the bar.

**Ignored** (nothing registers, nothing throws): below `StickyBlocker` (horizontal scrollers `HScroll`, carousels / banner sliders, `NodeContext.slot()` item templates of repeaters, `data.scope`), inside a pinned copy,
below another in-flow sticky node (the outermost one is pinned, everything inside it with it), in the bottom / floating regions, on screens with `scroll != vertical`, beyond the third item in document order, with a
non-`true` flag. Not shared between the in-flow node and its copy: any other state (accordion open, carousel page, the horizontal scroll offset of a scrollable bar).

## 17. Category layout blocks (docs/CATEGORY_LAYOUTS.md)

`category.groups` (grouped grid) and `category.panes` (two-pane browser). A release without them is unchanged. Bad input never throws: numbers are clamped, unknown enum values fall back to the default,
malformed terms / lists are skipped. Files: `blocks/category_layouts.dart` (both builders, `CategoryTile`, `CategoryRailRow`), `data/data_layer.dart` (`categoryLayoutSource`), hooks in `blocks/lists.dart` (`sourceSpec`),
`screen/screen_host.dart` (prefetch), `render/node_view.dart` (`slot()`: scope `item` of `category.groups` is the category), `strings.dart` (`seeAll`, `allOf`, `recommendations`). Tests:
`test/engine/category_layouts_test.dart`; walkthrough: `integration_test/category_layouts_test.dart` (`tool/e2e/capture.sh <udid> build/cat_shots integration_test/category_layouts_test.dart`, shots `cl-NN`).

**Data.** ONE `terms` request per block. `categoryLayoutSource(type, props, resolvedSource)` is the only place that builds it (the block and the screen prefetch both call it, so they share one cache key): the query gets
`withChildren: true` and `childLimit` = the block's `childLimit` prop when > 0 (groups only), else the query's own `childLimit`, clamped 0..40 (0 / absent / garbage = the key is omitted: the server then sends all children); a missing source
falls back to `{taxonomy: product_cat, parent: 0, hideEmpty: true}`; a source of another kind is left alone and the block renders nothing (no request). Page size = `source.query.limit`, else 20 (the server clamps to 60). The disk / LRU cache keys
hash the whole query, so `withChildren` / `childLimit` are part of them. `Term.fromJson` reads `children` (absent or malformed = none; entries that are not maps are skipped); a category needs an id > 0 and a non-blank name or it is skipped, children
too. An old server (no `children`) degrades: groups hide every section when `hideEmptyGroups` (otherwise heading + the line "Nothing here yet"); panes show only the "All" tile. A section with only the parent tile (`includeParentTile`) still counts as
empty: "without children" is decided by the server's `children`.

**Tile** (`CategoryTile`): image area 1:1 (shape `rounded` = radius 0..48 [16] / `circle` = `ClipOval` / `square`; unknown = rounded), fill `tileBackground` else theme `surfaceAlt`, `imagePadding` 0..24 around the image (groups [8]; panes: 0 for `cover`,
8 for `contain`, there is no prop), `imageFit` `contain | cover`, label under it (`label` text style, weight 500, `labelLines` 1..3 with ellipsis, `center` or `start`; the label keeps its natural height, rows of tiles are top-aligned). Placeholder (no image, a
broken image, an unsafe url): `initial` = first grapheme of the name, uppercased (title style, text colour at 70 %, scaled down to fit), `icon` = `designerIcon('category')` filling 40 % of the image area. The "All (name)" tile (localized `allOf`) uses the
category's own image and the first letter of the category, not of "All". Press feedback = 60 % opacity. Tap = `openCategory` through `n.run` with scope `{item, index}` (analytics tap, double-tap debounce per tile). Semantics: button, label = name.

**`category.groups`**: Column of sections (24 px apart): heading row (`sectionTitle` text style: headline [default] | title | subtitle, 2 lines max, header semantics) + optional "See all" link on the end side (44 px tall, primary colour, chevron;
label = `viewAllLabel` when the designer set a non-empty one, else the localized `seeAll`; max 40 % of the width) + a `gridOf` of tiles (`columns` 3..5 [4], `gap` / `rowGap` 0..48 [12], tokens accepted). `childLimit` also trims client-side. The custom `item` slot
replaces the built-in tile for every tile INCLUDING the parent tile (its `item` is the parent with `name` = "All (name)"); the template is wrapped in a translucent tap target that opens the category (a button inside still wins). Loading = two skeleton
sections; error = retry row; nothing to show = `ListContentReporter(empty)` (an enclosing `section` hides itself); offline = the usual pill on top.

**`category.panes`**: `Row[rail, pane]` (start side = rail in RTL). **Rail**: width `railWidth` 72..140 [96], fill `railBackground` [surfaceAlt], scrolls on its own (`SingleChildScrollView`, own controller; never the screen's), rows min 56 px, label centred, `railLabelLines` 1..3 [3], unselected text muted / weight 500,
selected weight 700. `railStyle`: **bar** = row filled with `selectedBackground` [the page colour: screen background, else body background, else theme background] + a 4 px `accent` bar on the start edge (full row height, end corners rounded) + text colour; **pill** = row inset 6 px
horizontally with a 22 px radius, filled with `selectedBackground` when set (text colour) else `accent` at 14 % with `accent` text; **fill** = full-width row filled with `selectedBackground` when set (text colour) else `accent` with `onColor(accent)` text. `accent` [`$primary`].
`extraEntries` (≤ 4 valid entries: a non-blank `label` or an `icon`; icon above the label, 22 px) sit before (`extraPosition` start [default]) or after the categories; a tap runs the entry's `action` (scope `{item, index}`) and never selects. **Selection**: the tapped category id
(`initial: first` = the first category until the user taps, `none` = nothing, only the `top` slot). Kept in the widget state (stable `ValueKey` per node id, so rebuilds and release hot-swaps keep it) and in the route's `PageStorage` under `category.panes:<node id>` (so a block that
is disposed and rebuilt, e.g. a tab panel, restores it); a stored id that no longer exists falls back to the initial rule. The selected row is scrolled into view inside the rail only (positions are measured against the rail viewport; never `Scrollable.ensureVisible`, which would
move the page): fully visible = nothing, else centred (first time without animation, later 220 ms). **Pane**: its own scroll view (reset to the top on selection), the `top` slot first (full pane width, the nodes' own margin / padding apply, not re-faded), then a padded block (12 px) with the heading
(`headingFrom: category` = the name; `fixed` = `headingText`, else the localized `recommendations`), tiles (`columns` 2..4 [3], `gap` [12], `tileShape` circle [default] | rounded | square, `imageFit` cover [default] | contain, `labelLines` 1..3 [2]) and, when there is nothing to show,
"Nothing here yet" (`showAllTile: false` and no children). Selection cross-fades the heading + tiles in 160 ms (`AnimatedSwitcher`; no animation with reduced motion). Height: a block with `style.height` / `flex` / `aspectRatio` keeps it; a direct child of a vertical flex on a screen with
`scroll != vertical` gets `flex: 1` (the whole body); otherwise it fills the bounded height it is given, else `max(520, 70 % of the viewport)` (`panesFallbackHeight`). Loading = skeleton rail + tiles (clipped, never overflows a short block); error = retry row; no categories and no extra rows = nothing.
At most one pane block per screen is meant, but several render (each has its own state and scroll views).

## 18. Account layout blocks (docs/ACCOUNT_LAYOUTS.md)

`account.header` variants, `account.stats`, `account.orderTracker`, the new `menu.list` options and the `orders` screen's `status` param. A release without the new
props renders exactly as before. Bad input never throws: numbers are clamped, unknown enum values are the default, malformed lists / rows are skipped, a failing request
is "unavailable" (never an error banner). The designer's renderer (`designer/src/canvas/renderer/account.tsx`) is the reference for the anatomy. Files:
`core/models/summary.dart`, `core/repositories.dart` + `core/impl/repositories_impl.dart` (`AccountRepository.summary()`), `features/account/{account_summary,account_layout_kit,account_header,account_stats,order_tracker}.dart`,
`engine/blocks/menu_list.dart`, `features/commerce/orders/order_list.dart`, hook in `engine/screen/screen_host.dart` (`ScreenRuntime.refreshHooks`). Tests: `test/account/{account_summary,account_layouts}_test.dart`,
`test/commerce/orders_test.dart`; walkthrough: `integration_test/account_layouts_test.dart` (`tool/e2e/capture.sh <udid> build/acc_shots integration_test/account_layouts_test.dart`, shots `acc-NN`).

**`GET /me/summary`** → `AccountSummary` (`orders.total`, `orders.byStatus` with the seven statuses, `wishlist`, `addresses`, `notifications.unread`, `memberSince`; counts clamp at 0, unknown statuses are ignored; a body that is not a summary
at all — an HTML page, a WP error object — is a failure). `accountSummaryProvider` (`SummaryState{data, loading, failed}`) is shared by every block of the screen: **no request for a guest** (not even an explicit `load()`), one for a signed-in user the first
time a block watches it, cached 15 s in memory (`summaryClockProvider` is the test seam), concurrent loads share one request. It reloads on sign-in (a different user drops the old numbers at once; an answer arriving after a sign-out or for
another user is discarded), on app resume, on pull-to-refresh (blocks that show counts register a hook in `ScreenRuntime.refreshHooks` through `SummaryRefresh`; `ScreenHost._refresh` awaits them), and — debounced 600 ms into one request — when the
wishlist count differs from the one shown, when the cart goes from non-empty to empty (an order emptied it) and when `lastPlacedOrderProvider` is set; while no block watches it an event only marks the data stale and the next listener reloads. A failure keeps the
last good numbers of the same user (else none), a 404 / 405 / 501 (a server without the endpoint) is remembered until pull-to-refresh or another user. Blocks show `–` for an unknown count.

**`account.header`** — `variant` row (default and for any unknown value: today's look, avatar 56, 12 px above and below) | card | hero | centered | compact. `avatarSize` 40..120 (empty / garbage = the layout's: 56, 56, 88, 96, 40), `avatarShape` circle | rounded (radius 28 % of the size),
`textColor` else automatic: the node's own background (colour, gradient = mean of its stops with transparency laid over grey, image = dark) decides between white, the theme text and near-black by contrast (white wins near-ties); on the page / the card surface it is the theme text.
`hero` without a background of its own paints a 160° primary → primary-30 %-black gradient (top corners square unless the node gives per-corner radii, the bottom ones keep the node's radius), `card` a surface panel (radius `lg`, elevation `sm`, padding 16) — in both the node's padding moves INSIDE the panel
(`styledWithPanel`: per side, the sides the node leaves unset get the layout's 24 / 16 or 16), so an edge-to-edge screen's status-bar inset only changes the top. Lines: greeting (`{name}` = first name, else full name, else the placeholder is removed with the separator before it, and a leading `{name}, ` with the one after it),
name, email, member-since (`DateFormat.yMMMM` of the app language; the line is hidden while the date is unknown and the summary is only requested when `showMemberSince` is on), edit button = 44 px tap target with a 20 px `edit` glyph at the end (row / card / compact) or a pill (hero tinted, centered outlined) that
opens the `profile` screen of the release. Labels the designer leaves unset (registry default or empty) use the app's own localised text (`account_strings.dart`). Guests: avatar placeholder, "Welcome", `loginPrompt`; one tap target that opens the release's `login` screen (key `account.header.signIn`, chevron on row / card / compact),
or with `guestButtons` Sign in + Create account (`ThemedButton` sm, light filled + outlined on a dark panel) under the prompt, wrapping with large text — the header is then no longer one tap target; they open the `login` / `register` screens as modals.

**`account.stats`** — 1..4 rows (extra ones dropped, non-maps skipped, an unknown `kind` is `orders`; none = nothing is drawn). Value: orders / wishlist / addresses / notifications = the summary, cart = the local cart count (always known); a guest sees nothing (`hideForGuests`, default) or zeros without a request. `99+` above 99.
`divided` = one surface row (radius `md`) with 1 px dividers, `cards` = `surfaceAlt` tiles 8 px apart, `plain` = no surface; value `headline` 700 (scales down to fit), label `caption` muted (2 lines), optional 22 px icon in the primary colour (`showIcons`). Standard label (localised) / icon (`receipt_long`, `favorite_border`, `location_on`, `notifications`, `shopping_bag`) /
action (`navigate` to the release's screen of that kind) unless the item sets its own. 8 px above and below unless the node has a padding.

**`account.orderTracker`** — title (an explicitly empty title hides the heading), "View all" (primary colour, → `orders`), 1..6 steps (an unknown `status` is `processing`; a leading `wc-` is tolerated, the Odoo server never sends one): a 44 px `surfaceAlt` circle with the icon (default per status: `payments`, `inventory_2`, `pause`, `verified`, `cancel`,
`assignment_return`, `error_outline`), the label (`caption`, 2 lines; default "To pay", "Processing", "On hold", "Completed", "Cancelled", "Refunded", "Failed"), and a `$sale` pill (min 18 px, ring in the surface colour) on the top-end corner when `orders.byStatus[status] > 0` (absent while loading / failed). A step runs
`navigate orders {status}`. `card` = surface panel like the header's (node padding inside, 16 by default), `plain` = 16 px above and below. Hidden for guests (`hideForGuests`) or, when shown, without badges and without a request.

**`menu.list`** (`engine/blocks/menu_list.dart`) — `variant` card | plain | grouped | tiles (unknown = card). `iconStyle` plain | circle | rounded: a menu whose node does NOT carry the prop keeps its tinted 34 px rounded square (same rule as the designer); once present, plain = bare 28 px icon, circle / rounded = 36 px container with the icon on
the row's `tint` at 14 % or the accent at 12 % (a destructive row uses the error colour). `dividers` (default on) draws the 1 px lines of card / plain. Row fields: `value` (muted, ≤ 45 % of the row, before the chevron), `badgeText` (a fixed primary pill; it wins over the counter `badge`), `tint` (icon colour), `destructive` (label + icon
in the error colour, no chevron). `tiles`: `columns` 2..4 [3, non-numeric = 3, tablet override works] equal-width `surfaceAlt` tiles 8 px apart (rows stretch to the tallest), padding 12, the icon (plain 28 px / 44 px container) over a 2-line label, pill on the top-end corner, lock on the top-start one for `requiresAuth` guests;
`subtitle` and `value` are not shown. Tap = the row's `action` (through `requireAuth` when `requiresAuth`).

**`orders` screen `status` param** — `order.list` reads `params.status` (`orderStatusParam`: trimmed, lower-cased, a leading `wc-` stripped; only the seven order status keys `pending`, `processing`, `on-hold`, `completed`, `cancelled`, `refunded`, `failed` count, anything else = all): the chip is preselected, the request carries it, the filter bar is shown even when `showStatusFilter` is off, a status without a standing chip (`refunded`, `failed`)
adds one at the end; a changed param re-filters (`didUpdateWidget`).

## 19. Product layout blocks (docs/PRODUCT_LAYOUTS.md)

Gallery layouts + parallax, option styles, price layout, reviews carousel, `info.rows` and the app bar scroll effect / round buttons. A release without the new props renders exactly as before.
Bad input never throws: numbers are clamped, unknown enum values are the default, malformed rows are skipped. Files: `features/catalog/blocks/{product_gallery,product_purchase,product_info,product_reviews}.dart`,
`features/catalog/widgets/kit.dart` (`PriceView`, `CatalogImage.letterbox`, `propGiven`), `features/catalog/state/selection.dart` (`variationsFor`), `engine/blocks/info_rows.dart`,
`engine/screen/{app_bar_scroll,screen_scroll,app_bar,screen_host}.dart`. Tests: `test/catalog/product_layouts_test.dart`, `test/engine/{app_bar_scroll,info_rows}_test.dart`; walkthrough:
`integration_test/product_layouts_test.dart` (`tool/e2e/capture.sh <udid> build/pl_shots integration_test/product_layouts_test.dart`, shots `pl-NN`; the product's photos are crops served by a throw-away `python3 -m http.server 8765`, see the file header).

**One scroll offset.** `ScreenHost` keeps ONE `ValueNotifier<double>` with the body's vertical scroll position (`ScrollMetrics.pixels` of the depth-0 vertical scroll notification: the same scroll view the pinned-blocks controller of §16 drives, so there is one position, not two) and publishes it twice: as `EngineAppBar.scrollOffset` and through `ScreenScroll` (an `InheritedWidget` whose listenable never changes, so nothing above a consumer rebuilds on a scroll tick).
The notification listener is installed when the screen has a transparent app bar, is edge-to-edge, or contains a `product.gallery` with `parallax` on (`nodeUsesParallax`, own props or tablet override, checked once per node) and scrolls
vertically; any other screen is built as before.

**`product.gallery`** — layouts `carousel` (default and any unknown value) | `thumbs` | `grid` | `peek` | `rail` | `mosaic`; `fit` cover | contain (contain letterboxes on surface-alt: `CatalogImage.letterbox`); `gap` 0..24 (a node that does not carry
`gap` keeps the old look: the grid's 4 px, everything else 8); `thumbsPosition: end` (thumbs only); `parallax`. One picture = that picture alone (carousel path, no rail / indicator / peek) in every layout except `grid` (its own single tile);
none = the placeholder. A variation image still jumps the pager to its picture (not in `grid` / `mosaic`).
`peek`: `PageView(viewportFraction: .88, padEnds: false)`, each page `Padding(end: gap)` (page = `(0.88 W - gap) / aspectRatio` tall), the indicator (`dots | number | none`) is centred under the active page; RTL mirrors by itself. `rail`: `Row[64 px rail, gap, big pager]`
(`railAtStart`; `thumbs` + `end` is the same row with the rail last): the rail is a vertical `ListView` (own controller, `primary: false`, clamping) at most `min(big picture height, 5 thumbs)` tall, 64 px squares `gap` apart, the selected one has a 2 px `primary`
border (1 px border colour otherwise; the box keeps its 64 px) and is kept in view when the big picture is swiped; the big picture is the same pager as the carousel (swipe, zoom button, variation jump). `mosaic`: `Row[Expanded(2) big, gap,
Expanded(1) Column[small, gap, small]]`, height `W / aspectRatio`, "+N" (N = pictures - 3) on the last tile, a tap opens the viewer at that tile's index (`zoom` on); two pictures = big + one full-height tile.
**Parallax** (`engine/screen/screen_scroll.dart`): `ClipRect(ParallaxBox(offset, child: RepaintBoundary(media)))`. `RenderParallaxBox` listens to the offset and only repaints (no layout, no rebuild): it paints its child `0.5 x clamp(offset, 0, height)` lower
(`parallaxShift`) and mirrors that in hit testing and `applyPaintTransform`. It is 0 unless the box sits at the top of a vertical `RenderViewportBase` (`getOffsetToReveal(this, 0) <= topPadding + 1`, measured when the page first scrolls and again after a
relayout; `topPadding` = the body's MediaQuery top padding, so a transparent bar / edge-to-edge screen counts), negative offsets (overscroll) are 0. The media layer moves; overlays (indicator, zoom button, video chip) and a thumbnail rail stay in place.
Without a `ScreenScroll` in scope (previews, tests, a screen that does not scroll) nothing is added.

**`product.variations`** — `variant` adds `segmented` (one bordered group of equal cells, 1 px dividers, `primary` fill + `onPrimary` text for the chosen one, struck + muted when unavailable; cells per row = how many fit the longest label at the
current text scale, rows join with a divider) and `cards` (a grid of cards, 2+ per row about 104 px apart: picture, label, price; chosen = 2 px `primary` border; unavailable = struck, 50 %). A card's price / picture come from the variations that use the option
and agree with the OTHER chosen options (`ProductSelection.variationsFor`, in-stock ones first): the price is the cheapest of them; when the options' prices differ a dearer card shows `+<difference>` (store currency), the cheapest one its price; pictures are shown
only when the options do not all share one (else every card would show the same picture). Unknown variants are `chips`. `showSelectedLabel` makes the chosen value bold ("Color: **Black**"; without it the heading is as it always was: a muted ": Black").
`guideLabel` is an underlined link at the END of ONE attribute's heading row (the contract does not say which: the attribute named "size" / "مقاس", else the last one; `guideAttributeIndex`), at most half the row wide, a 44 px tall target; `guideAction` runs through
`n.run` (a label without an action is plain underlined text).

**`product.price`** — `layout: stacked` = a column (price, then a wrap of the struck regular price and the savings); `savingsStyle: pill` = a solid sale-coloured pill (`saleColor` else `$sale`, white text, dark on a light colour) "-25%" / "Save $15.00" (`savePrice`, needs the
store currency like the old "-$15.00"); `text` (default) keeps the soft tinted badge it always had.

**`product.reviews`** — `layout: carousel`: `SingleChildScrollView(horizontal, SnapPhysics(292))` over `IntrinsicHeight(Row)` of 280 px cards, 12 px apart (not clipped by the block's own padding: the cards bleed to the screen edge), as tall as the tallest: stars, text (4 lines), author (+ verified tick) and date on the last line (both ellipsize
before they can overflow). The summary, "show more" and "write a review" are as in the list; unknown layouts are the list.

**`info.rows`** (`engine/blocks/info_rows.dart`; `kScopePureTypes`, `kShrinkInRow`) — 1..8 rows (extra ones dropped; non-maps and rows with neither a title nor an icon skipped; nothing left = nothing drawn). Title / subtitle are translatable + bindable, `icon` goes through the
release's icon set (`NodeContext.iconOf`), `iconColor` default `$primary`. `list`: rows min 40 (48 with an action), 12 px above / below, title `body` 600, subtitle `bodySmall` muted, a chevron (`AppIcons.chevronRight`, mirrors in RTL) only when the row has an action, a 1 px
border-colour line above every row but the first unless `dividers` is off. `grid`: `columns` 2..4 [2] equal cards 8 px apart (rows as tall as their tallest card), surface-alt, radius `md`, padding 12, icon, title (`label` 600), subtitle (`caption` muted). `chips`: a `Wrap`
of surface-alt pills (icon 18 + title only, 2 lines at most). `iconStyle`: plain = the bare glyph (28 / 26 px box), circle / rounded = a 40 px container (the glyph 20 px) filled with the icon colour at 14 %. A row with an action is a button (semantics label =
"title, subtitle"; the action runs through `n.run`, so `requireAuth`, analytics and the double-tap guard apply); the others merge their text into one semantics node.

**App bar** (`engine/screen/app_bar_scroll.dart`, `app_bar.dart`) — `appBarScrollAt(offset)` is the pure mapping (also implemented by the designer's Preview): `t = clamp(offset / 80, 0, 1)`; `barOpacity = titleOpacity = iconT = t`, `backingOpacity = 1 - t` (NaN / negative = 0, +inf = 80).
`scrollEffect: solidify` only acts with `mode: transparent` (`appBarSolidifies`; any other mode ignores it): the bar's fill is `appBar.background`, else the theme's SURFACE colour, at `barOpacity`; the 1 px bottom divider (border colour) and the title use the same opacity; the icons are
`Color.lerp(appBar.foreground ?? white, theme text colour, iconT)` (the end colour is always the theme's text colour); the status bar icons follow the over-image icon colour until the bar is half solid, then the solid colour. Without an offset source the bar rests at its start state.
`buttonStyle: circle` puts a 40 px round backing behind the leading button (back / close / menu) and every action icon, inside a 48 px tap target (`IconButton` without padding): in a transparent bar black at 35 % x `backingOpacity` (so it follows the bar:
`1 - t` with `solidify`, `1 - p` of the older hero fade without it; a transparent circle bar also draws its icons in the over-image colour), in every other mode `surfaceAlt`. `plain` (default) keeps the stock icon buttons (and the older translucent scrim of a transparent bar, which `solidify` does not draw: its icons are white).
Interplay: `edgeToEdge` with a transparent bar already pushes the first child below status bar + toolbar, so the bar solidifies over the part that scrolls under it; the status-bar strip (`_EdgeStatusBar`) belongs to `hidden` bars and is not involved; the pin line of
pinned blocks (§16) is the body's MediaQuery top padding = status bar + toolbar for a transparent bar, so pinned blocks always start BELOW the bar and, once it is solid (80 px), nothing is ever hidden under it; before that (a pin that triggers within the first 80 px) it
overlaps the still see-through bar. The offset comes from the same notifier as the parallax gallery, not from the pinned-blocks controller's own scroll listener.

Fix found by the walkthrough: `product.quantity` (and the external-product add-to-cart button, the rating link, the size-guide link) wrapped itself in an `Align` without `heightFactor`, which fills a BOUNDED height — in the screen's bottom region (a `Scaffold.bottomNavigationBar`, bounded by the screen height) a quantity stepper made the buy bar as tall as the screen and the body vanished. They shrink-wrap their height now (`heightFactor: 1`; regression test in `test/catalog/product_layouts_test.dart`).

Deviations from "no change for old releases": none. Interpretation choices the designer must match: the size-guide link's attribute; `+delta` and the picture rule of the option cards; the grid keeps its 4 px gap unless the node sets `gap`; peek pages, rail thumbnails
and mosaic tiles have no rounded corners other than their thumbnails' 7 px (the node's own `radius` clips the whole gallery).

## 20. Cart, checkout and order-success blocks (docs/CART_CHECKOUT_LAYOUTS.md §14)
`cart.items` (layout, quantity style, savings, save for later, `empty` slot), the new `cart.freeShipping`, `cart.totals` / `cart.checkoutButton` / `cart.coupon` variants, `checkout.flow` (progress, payment and address cards, density, trust row, sticky Place order), `checkout.summary` variants and `order.success` (classic, celebration, receipt) live in `lib/features/commerce/{cart,checkout,orders}/`; the one engine addition is `lib/engine/screen/dock.dart` (a bar fixed to the bottom of a screen, created by `ScreenHost` only for a screen whose body has a `stickyPlaceOrder` flow). Cross-sells (`crossSells` sources) wait for the app's own cart before requesting. Tests: `test/commerce/{cart_layouts,checkout_layouts}_test.dart`, `test/engine/cart_checkout_engine_test.dart`; walkthrough: `integration_test/cart_checkout_layouts_test.dart` (`tool/e2e/capture.sh <udid> build/cc_shots integration_test/cart_checkout_layouts_test.dart`, shots `cc-NN`; fake in-memory data).

