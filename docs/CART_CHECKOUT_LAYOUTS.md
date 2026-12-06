# Cart, checkout and order-success layouts

Cart, checkout and the order confirmation are system screens made of system blocks (`cart.items`, `cart.coupon`, `cart.shipping`, `cart.totals`,
`cart.checkoutButton`, `checkout.flow`, `checkout.summary`, `order.success`). They were configurable only in small ways. This adds the pieces of the
polished carts and checkouts shoppers know from large apps and ready-made screen layouts. Registry-driven (`schema/registry.src.mjs`); screens that
use none of the new options render and behave exactly as before. The money logic (totals, coupons, shipping rates, payment, idempotency, the pay
bridge) is NOT touched: only presentation and two read-only data additions.

## 1. `cart.items`
New props: `layout` list | cards [list] (cards: every line in a rounded surface card, radius `lg`, padding 12, 88 px image), `quantityStyle` stepper | pill | compact
[stepper] (pill = a rounded pill with − count + inside; compact = small inline −/count/+), `showVariation` [true] (attribute line under the name),
`showSavings` [true] (crossed-out regular price and a “You save …” caption on sale lines), `moveToWishlist` [false] (an extra “Save for later” action that moves
the line to the wishlist: a second swipe action in `list`, a text button in `cards`; needs sign-in like the wishlist does), and an optional slot `empty`
(any blocks) shown INSTEAD of the built-in empty state when the cart is empty (designer: a drop zone; empty slot = the built-in state). Existing `compact`,
`showImage`, `swipeToRemove` keep their meaning.

## 2. `cart.freeShipping` (new, Cart & checkout)
Props: `message` (translatable [“Add {remaining} more for free shipping”]; `{remaining}` and `{threshold}` are replaced by the formatted amounts),
`successMessage` [“You've unlocked free shipping!”], `showWhenQualified` [true], `variant` card | bar [card], `icon` [local_shipping], `barColor` [$primary].
Behaviour: reads `freeShipping` from the cart (§9); hidden when the cart is empty, when `freeShipping.threshold` is null (no applicable free-shipping rule), or when `!qualified && remaining == 0`
(the `both` case of the shared rule: minimum met, free-shipping coupon still missing; the Odoo server never produces it, other servers might; never show “Add $0.00 more”); progress = `qualified ? 1 : clamp((threshold − remaining) / threshold, 0, 1)` (NOT from `totals.subtotal`: the
rule compares after coupons), animated over 250 ms; qualified → `successMessage` with a check icon (hidden when `showWhenQualified` is false). `{remaining}` = the formatted `remaining`, `{threshold}` = the formatted `threshold`.
`card`: surface card (radius `lg`, padding 12) with icon, text and a 6 px rounded bar under it; `bar`: the text over a full-width bar without a card.

## 3. `cart.totals`
New props: `variant` card | plain | receipt [card] (receipt = dotted leader between each label and amount, tabular figures, a dashed divider above the total), `showSavings` [true]
(a “You saved $X” row in the success colour when savings > 0; savings = coupon discounts + Σ (regular − price) × qty of sale lines; hidden when 0). `breakdown` unchanged.

## 4. `cart.checkoutButton`
New `variant` button | bar [button]: `bar` = one full-width bar for the `bottom` region: start = caption “Total” (`caption`) over the amount (`headline`, bold), end = the checkout button;
with `showTotal` false the amount is hidden and the button fills the bar.

## 5. `cart.coupon`
`variant` gets a third value `chip`: a compact row “Have a promo code?” with an add icon that opens the same sheet as `sheet`; applied coupons show as removable chips under it.

## 6. `checkout.flow`
New props: `progress` none | dots | bar | numbered [numbered] (only for `variant: steps`; numbered = circles 1-2-3 with the step name under the current one, connected by lines, completed steps with a check),
`paymentStyle` list | cards [list] (cards: full-width selectable cards, radio at the start, gateway icon/title/description), `addressStyle` form | cards [form] (cards: a signed-in shopper with saved addresses
picks one from selectable cards followed by an “Add new address” card that reveals the form; guests and shoppers without saved addresses get the form), `stickyPlaceOrder` [false]
(a bar fixed to the bottom of the block's screen with the order total and the primary action: “Continue” until the last step, then “Place order”; it replaces the in-flow primary button), `density`
comfortable | compact [comfortable], `showTrustRow` [true] (a small “Payments are encrypted” caption with a lock icon under the primary action). The flow's validation, gateway handling, idempotency keys and pay bridge are unchanged.

## 7. `checkout.summary`
New `variant` card | plain | bar [card]: `bar` = a collapsed one-line bar “Order summary · $total ▾” that expands to the lines; it ALWAYS starts collapsed (`collapsed` applies to card / plain only and is hidden in the inspector for `bar`).

## 8. `order.success`
New props: `variant` classic | celebration | receipt [classic = today's look], `showTrackButton` [true] + `trackLabel` [“Track order”] (opens the `order` screen with the id), `showContinueButton` [true] +
`continueLabel` [“Continue shopping”] (navigates home). `celebration`: an animated check (scale in over 400 ms) over a confetti burst (same drawing and seeding as the `particles` block, effect confetti, 40 particles,
one run, no loop, static when the OS asks for reduced motion) above the title and message. `receipt`: the details in a ticket card (surface, radius `lg`, `style.edge` notch on the start and end sides at the dividing line,
dashed divider) listing order number, date, payment method, item count and the total in bold, then the buttons. `title`, `message`, `showDetails` unchanged.

## 9. Data
* `GET /cart` (and every cart mutation response that returns the cart, `GET /checkout`, merge, reorder) gains `freeShipping: { threshold: int|null, remaining: int, qualified: bool }` in minor units. `threshold` comes from Odoo's "free if order amount is above" setting of the
  first delivery method that can serve the cart and has one (not a rule-based method), converted to the order's currency; the compared amount is the order total without delivery, after discounts, taxes included, exactly as the delivery method compares it; a free-shipping reward of a loyalty program counts as qualified;
  no applicable rule (no delivery method, a cart that needs no shipping, a delivery method that is free for everybody, no method with a minimum) → `threshold: null, remaining: 0, qualified: false`. When `qualified` is true `remaining` is 0 (also when a free-shipping reward is applied below the minimum). An empty cart returns the threshold with `remaining = threshold`, `qualified: false`. Existing cart fields are unchanged. Implemented in `services/shipping.py` (`Shipping.free_shipping`) and the pure `lib/appcanvas/free_shipping.py`.
* The `products` data source already supports `crossSells`; scope precedence: `scope.productIds` (the app sends its cart's product ids) > `scope.productId` > NEW the cart of the request (signed-in bearer's cart, else the cart named by a
  valid `X-AC-Cart` token; read-only, creates nothing; invalid/missing token → empty result, HTTP 200). Excludes products already in the cart. The app/designer need no new query keys. An empty or unavailable result simply
  renders no rail. Client rule: the app must not request cross-sells before its cart has loaded (the empty-cart cache key would otherwise hold the server cart's result).

## 10. Templates
Cart: **Cart — classic with buy bar**, **Cart — free shipping & upsell**, **Cart — minimal quick**, **Cart — friendly empty state**. Checkout: **Checkout — step wizard**, **Checkout — one page**, **Checkout — accordion & trust**.
Order success: **Success — celebration**, **Success — receipt**. Sections: **Free shipping progress**, **Cart cross-sells rail**, **Trust & payment rows**, **Empty cart state**. The `quick-delivery` app uses free shipping & upsell
(cart), one page (checkout) and celebration (success).

## 11. Where the feature lives
Addon (cart `freeShipping`, cross-sells with the cart token, validator), designer (system-block placeholders with sample cart data, inspector), Flutter engine (blocks keep every existing behaviour; new presentation
only), templates. Every registry entry of this feature has validator coverage, designer canvas rendering with inspector editing, an engine builder and tests. The existing commerce tests
(cart, coupons, checkout, idempotency, payment return) pass unchanged.

## 12. Addon notes (cart `freeShipping`, cross-sells, validator, tests)
Code: `services/shipping.py` (`Shipping.free_shipping`, the rule lookup), `lib/appcanvas/free_shipping.py` (`none()` and `assemble()`, the pure decision), `services/cart_serializer.py` (puts the field into the cart), `services/cart_token.py` and `models/sale_order_cart.py` (`_cart_template_ids`, the read-only cart of a request for cross-sells),
`services/data_sources.py`. Tests: `tests/py/test_cart_layouts.py` (pure), `addons/taqnix_appcanvas/tests/test_cart_customer.py` (`TestCommerceCartShipping`: `freeShipping` against real delivery methods), `test_cart_http.py` (cross-sells over HTTP), additions in `tests/py/test_registry.py`, `test_validator.py`, `test_compiler.py`.
Money logic (totals, coupons, rates, payment, idempotency) is unchanged: the new read only looks at the delivery methods and the order.

### 1. `Cart.freeShipping`

Added to the cart serializer, so it is on `GET /cart`, every cart mutation response (`POST/PUT/DELETE /cart/...`, `PUT /cart/customer`,
`PUT /cart/shipping`, `POST /cart/merge`, `DELETE /cart`), `GET /checkout` (`cart.freeShipping`) and, by construction (same serializer), `POST /checkout` and the account `reorder` response.
Key position: after `shipping`, before `customer`.

```json
"freeShipping": { "threshold": 5000, "remaining": 1000, "qualified": false }     // minor units
"freeShipping": { "threshold": null, "remaining": 0,    "qualified": false }     // no applicable rule
```

**Rule source (live, never cached):** the first delivery method of those that can serve the cart (`order._get_delivery_methods()`) that has "free if order amount is above" set (`free_over` with an amount above 0) and is not a rule-based method (`base_on_rule`).
`threshold` = its amount, converted from the company currency to the order's currency, in minor units. If a method without "free if order amount is above" whose rate for this cart is 0 (free for everybody) can serve the cart, there is no goal: the null shape.

**Comparison:** the amount is `order._compute_amount_total_without_delivery()` (after discounts, taxes included, the way `delivery.carrier.rate_shipment` compares it); `>=` the threshold. The decision is `free_shipping.assemble(rule, before, after, coupon, empty)` with `requires = "either"`: qualified when the minimum is met OR a free-shipping reward is applied
(`order._get_free_shipping_lines()`, from `website_sale_loyalty`); `before` and `after` are the same amount here (the delivery method has no "ignore discounts" switch).

| situation | `threshold` | `remaining` | `qualified` |
|---|---|---|---|
| below the minimum | min | `min − amount` | false |
| at / above the minimum | min | 0 | true |
| below the minimum, a free-shipping reward is applied | min | 0 | true |
| empty cart | min | = min | false (even with a reward) |
| no rule (see below) | null | 0 | false |

No rule = null shape: no delivery method can serve the cart (shipping off); a NON-empty cart that needs no shipping (services only); every method that can serve the cart is free for everybody; no method has a minimum. Several delivery methods with minimums: the first in the store's order wins.
`assemble` also knows the `both` and `min_amount` variants of the shared contract (a client must still handle `!qualified && remaining == 0`), but the Odoo server never produces them.

Clarifications to the rules above:
* When `qualified` is true, `remaining` is **0** also in the reward case (the amount is below the minimum there).
* A **services-only non-empty cart** is the null shape (nothing to ship, a progress bar would be wrong).
* Only fixed-price and free-over delivery methods were run against this rule; carriers that quote a price per rate (UPS, DHL, pick-up points) are called through the same `rate_shipment` but not tested.

#### What the client does with it (already in §2)
* **Progress must be computed from `threshold` and `remaining`, not from `totals.subtotal`:** `progress = qualified ? 1 : clamp((threshold − remaining) / threshold, 0, 1)`.
  `cart.totals.subtotal` is the subtotal BEFORE coupons, while the rule compares AFTER discounts: with a 20 % coupon the
  subtotal can be 52.50 (105 % of 50.00) while the shopper is still 8.00 short. Also a free-shipping reward is qualified with an amount below the minimum.
* **Hide the block (or show nothing) when `!qualified && remaining == 0`** (never produced by the Odoo server, but legal in the shared contract): "Add $0.00 more for free shipping" would be shown otherwise.
  Also hide when the cart is empty (as the contract already says) and when `threshold` is null.

### 2. Cross-sells from the cart of the request

Today's supply of `scope.productIds`: the Flutter app (`app/lib/engine/blocks/lists.dart` `sourceSpec`) reads `cartProvider` and, when the query has
`crossSells`, passes the cart items' `productId`s to `specFromSource` → `DataSpec.productIds` → `POST /data/batch` `scope.productIds` (empty = key
omitted). The designer's `/admin/data` sends none (the canvas uses sample data; the inspector warns that cross-sells come from the customer's cart).

Implemented (`services/data_sources.py` with `appcanvas.catalog.hooks._cart_template_ids`, overridden in `models/sale_order_cart.py`): for a `products` request with `crossSells: true`:
1. `scope.productIds` from the app (as before) wins; 2. else `scope.productId` (a product screen; as before); 3. else the products of the cart of the
request: the signed-in shopper's own cart (bearer) or, for guests, the cart
named by a VALID `X-AC-Cart` token (HMAC + token expiry checked). A variant line counts as its
parent product, duplicates once; the result excludes the products already in the cart, only public products,
at most `perPage` (`total`/`totalPages` as usual). The cross-sells of a product are its "Accessory Products" (`accessory_product_ids`).
* No / forged / expired / foreign token, bare guest key, no cart → `{items:[], total:0, totalPages:0, kind:'products'}`, HTTP 200, no `error`.
* The read is read-only: no cart is created and no `X-AC-Cart` header is issued (an anonymous cross-sells request creates nothing).
* A signed-in request ignores a guest token sent along (the account's cart wins).
* The designer's `/admin/data` (admin mode) never reads a cart.
* Cache: the public cache key carries the cart's SORTED product ids in `scope.productIds` (never the shopper): equal carts share one entry, different carts never
  see each other's result, a request without a cart shares the key of "no ids" (empty). Nothing else about caching changed.
* Client hazard to know about: if the app sends the request while its OWN cart state is still empty/loading (no `productIds` in the scope), the server now answers
  from the server cart and the app caches that under its "empty cart" key (`scopeKey` = `|`), so for up to the TTL the key of a truly empty cart can show the cross-sells of a
  cart that has since been emptied. Fix on the client (not done): wait for the cart before requesting, or include the cart state in the cache key for `crossSells`.

### 3. Validator / compiler

Everything new is registry-driven; no code change was needed in `lib/appcanvas/validator.py` or `compiler.py`. Verified (and covered by tests): enums, booleans
(0/1 are coerced with a `coerced_prop` warning, `"yes"` / `7` are `invalid_prop`), translatable strings (text, translation map, one `{{binding}}`; `{remaining}` /
`{threshold}` are plain text), `icon` and `color` props, `when`-hidden props still validated, `cart.freeShipping` placeable wherever `cart.totals` is (no scope,
required nowhere, leaf, no slot), the `cart.items` slot `empty` (any block, NOT required, blocks inside report their own codes with the slot path
`…slots.empty[2].props.src`, `product.price` inside it is `scope_unsatisfied`, an unknown slot is `unknown_slot`). **No new validation code or warning** was added
(nothing was clearly useful: `stickyPlaceOrder` + a bar `cart.checkoutButton` live on different screens). `docs/VALIDATION_CODES.md` (the `invalid_prop` row) and `docs/SPEC.md`
(Cart shape, "Cart free-shipping progress", data batch `crossSells`) are updated. `schema/types.ts` lists no cart fields, so nothing was added there.
Compiler: the new props and the slot compile as authored (images in the slot resolved, hidden blocks dropped, symbols inlined, nested `product.list` slot kept),
compile is a fixed point on its own output, the shaped release keeps the slot a list.

### 4. Tests

The commands, the counts of the last run and the live API test are in `docs/TESTING.md`.

| command (from the project root) | covers |
|---|---|
| `python -m unittest discover -s tests/py -t .` | registry (87 components + every new prop / enum / slot), validator, compiler, `free_shipping.assemble` (pure) |
| `--test-tags /taqnix_appcanvas:TestCommerceCartShipping` (inside Odoo, see `docs/TESTING.md`) | `freeShipping` with real delivery methods (fixed price and free over an amount, the threshold in minor units, an empty cart, a method that is free for everybody, a cart that needs no shipping, the chosen method turning free when the cart grows) |
| `--test-tags /taqnix_appcanvas:TestCommerceCartHttp` | the same over HTTP; `crossSells` over `POST /data/batch` with a guest token, a bearer user, a forged token and a signed-in shopper that sends a guest token |
| `flutter test` (in `app/`) | the Flutter blocks of this feature (`test/commerce/`), including the template smoke test on the shipped apps |

### 5. Not verified

* Delivery carriers other than fixed price and free-over-an-amount (rule based, UPS, DHL, pick-up points); several packages do not exist (the cart has one package).
* Carriers that need an address before they can quote (the rate is computed once the customer's address is on the cart).
* The Flutter app was not run against a live store for the new field; the live API test (`app/test_live`) predates the free-shipping read.

## 13. Designer notes (cart, checkout, order success)

Code: `designer/src/canvas/renderer/cart.tsx` (renderers of all nine blocks), `cart-logic.ts` (pure rules, strings), `canvas/PreviewCart.tsx` (canvas switches), `model/block-hints.ts`; tests `cart-logic.test.ts`, `cart.test.tsx`, `inspector/cart-inspector.test.tsx`, `PreviewCart.test.tsx`.


#### Sample data and how to preview every state
* `sampleCart()` (api/mock-data.ts) now carries `freeShipping: { threshold, remaining, qualified }` in minor units (the final server shape). The sample subtotal is $351.00 and the rule asks for $400.00:
  `below` = threshold $400.00 / remaining $49.00 / not qualified; `reached` = threshold $400.00 / remaining 0 / **qualified although the subtotal is below the threshold** (the server compares after coupons);
  `none` = `{ threshold: null, remaining: 0, qualified: false }`. The "minimum met, coupon missing" response (`!qualified && remaining == 0`) has no preview switch; tests pass it through `scope.cart.freeShipping`.
  Sale lines already existed (Cotton Tee $24 instead of $32 x 2, Headphones $249 instead of $299 x 1); a Color line was added to the headphones (the tee has Size / Color), the mug is a plain line.
  Savings of the sample cart: sale lines $66 + coupon $10 = **$76.00**.
* Preview scope: `sim.freeShipping` (`below` | `reached` | `none`, default `below`) next to the existing `sim.cartCount` (0 = empty cart). Both reach the blocks through `scope.cart`
  (`count`, `freeShipping`; a test or a template preview can also pass `items`, `coupons`, `totals`). An empty cart zeroes the totals and removes coupons.
* **Edit mode**: a floating "Preview cart" control on the canvas (`PreviewCart.tsx`, same place and look as "Preview as Member / Guest"): `With items | Empty`, and `Free shipping: Below | Reached | No rule`
  (the second row only on a screen that has `cart.freeShipping`). They show on any screen with a cart block, and stay while the preview is not in its default state, so the way back is always there.
  **Preview mode**: the existing "Simulate" popover has a `Free shipping` select and the existing `Items in cart` number (0 = empty).
* `checkout.flow` now also triggers "Preview as Member / Guest" (a signed-in shopper has saved addresses: `sampleAddresses`, or `scope.user.addresses` when a test passes some; guests and an empty list get the form).

#### Blocks (what the canvas draws; where it chose something the contract left open)
* **cart.items**: list = rows with a divider, 84 px image; cards = surface card, radius `lg`, padding 12, 88 px image; `compact` = 56 px image in both. The per-line "$24.00 each" row of the engine is drawn too (not in compact).
  `showSavings`: crossed-out regular unit price beside "each" (compact: the crossed-out line price beside the price) and a success-coloured caption "You save $16.00" = (regular - price) x qty; both only on sale lines.
  `quantityStyle`: stepper = the bordered stepper (as before), pill = a 36 px tonal pill (surface-alt, no border) with - count +, compact = 26 px round outlined -/+ around the count, no container.
  `moveToWishlist`: cards = a text button "Save for later" (favourite_border) at the start under the price; Preview runs `requireAuth` then `toggleWishlist` (toast, wishlist count + 1; a guest is sent to the sign-in screen), Edit runs nothing.
  List = the second swipe action: **only an editor hint** (caption + a "Save" and a "Remove" chip) because a swipe cannot be drawn at rest; the hint is not drawn in Preview (the engine has none). The canvas reads "save" as the swipe to the start side and "remove" as the swipe to the end side.
  `empty` slot: an empty cart draws the slot's blocks INSTEAD of the built-in state (drop zone `data-slot-owner / data-slot="empty"`, Layers row "Empty cart state (optional)" and the Inspector contents card come from the registry). Without slot blocks the built-in state is drawn and, in Edit, a compact dashed drop zone under it.
  With items, Edit shows the zone (or the slot's blocks in a dashed frame) under the lines only while the block, or a block inside the slot, is selected.
* **cart.freeShipping**: hidden for an empty cart, `threshold` null, a missing `freeShipping`, `!qualified && remaining == 0` (never "Add $0.00 more"), or qualified with `showWhenQualified` off. Preview draws nothing; **Edit draws a dashed one-line note** naming the reason ("Free shipping progress: hidden while the cart is empty / hidden, the store has no free-shipping rule / hidden, the minimum is met but free shipping needs more (a coupon) / hidden once free shipping is reached") so the block stays selectable.
  Progress = `qualified ? 1 : clamp((threshold - remaining) / threshold, 0, 1)`, never from `totals.subtotal`; the reader also forces `remaining` to 0 when `qualified`. The fill is a CSS width transition of 250 ms (none under reduced motion), first drawn from 0. Message: `{remaining}` / `{threshold}` replaced with the formatted `remaining` / `threshold` (every occurrence; in an RTL canvas wrapped in left-to-right isolates).
  Card = surface, radius `lg`, padding 12, icon 22 + text + 6 px bar. Bar = icon 18 + text over the bar, no card (the contract names no icon for `bar`; the canvas keeps it). Qualified: `check_circle` in the success colour replaces the icon, the text is `successMessage`, the bar stays `barColor` and is full. The track is `barColor` at 18 %.
* **cart.totals**: card (old look), plain (no card), receipt (card + dotted 2 px leader from label to amount, tabular figures, dashed divider above the total). The "You saved" row follows the total, label and amount in the success colour, with a leader in receipt. Amounts are isolated left-to-right so "-$10.00" keeps its sign in RTL.
* **cart.checkoutButton**: `bar` = a row, "Total" caption over the bold headline amount at the start, the (lock) button at the end, no own padding or border (the `bottom` region draws its divider). `showTotal` off hides the amount and the button fills the row. Disabled with an empty cart.
* **cart.coupon** `chip`: 44 px row (offer icon, bold "Have a promo code?", a 28 px tinted circle with `add`), no card; applied coupons are the same removable success chips as `inline`. It opens nothing in the canvas (neither does `sheet`).
* **checkout.flow**: `numbered` = 28 px circles joined by 2 px lines (done = primary + check, current = primary + number, todo = surface-alt), the step name under the current circle only (first step: aligned to the start edge, last: to the end edge, middle: centred); `dots` = 8 px dots, the current one 22 px wide; `bar` = a 4 px bar at (step + 1) / steps; `none`. Only for `variant: steps`.
  `paymentStyle: cards` = card with the radio at the start, a 40 px icon tile, bold title and caption description (sample gateways: card / Apple Pay / cash on delivery); `list` = the old row with the radio at the end.
  `addressStyle: cards` = a card per saved address (radio, label + "Default" pill, name, street, city, phone) + a dashed "Add new address" card; choosing it reveals an EMPTY address form. Preview selects; Edit only draws.
  `density: compact` = flow gap 10 (14), section gap 6 (10), card padding 8 (12), field height 40 (48).
  `stickyPlaceOrder` = see below. `showTrustRow` = centred caption + lock under the in-flow primary action; with `stickyPlaceOrder` the row stays in the flow at the end (there is no in-flow action to sit under).
* **checkout.summary**: card = the old look (count, total, chevron), plain = the same without the surface, bar = one 32 px line "Order summary · $374.18" + chevron on a surface bar (radius `md`) that expands to the lines. Start state: an explicit `collapsed` always wins; the one-line `bar` ALWAYS starts collapsed (the palette seeds `collapsed: false`, which does not apply to it). Edit draws the start state; Preview toggles.
* **order.success**: buttons: `Track order` (filled, full width, `navigate order` with `params.id`) and `Continue shopping` (text); an empty label falls back to the built-in text (Arabic canvas: Arabic). `classic` = old look + buttons. `celebration` = the check disc pops in over 400 ms (scale 0 → 1.08 → 1) above a 300 px confetti layer behind the content: the `particles` drawing (`.acp--confetti`) with the **same seed and numbers** (`particleLayout(nodeId, 40)`), every piece falls ONCE (`animation-iteration-count: 1`, fall = dur / 3 seconds, start delayed by `phase x 0.5 s`), colours cycle through the theme tokens primary, secondary, success, warning, sale, rating. Reduced motion: the existing `.acp-p { animation: none }` rule leaves the static scatter, the pop is skipped.
  `receipt` = smaller check (72), title, message, then the ticket: surface card, radius `lg`, **a grid of two equal-height halves around a dashed divider** (`1fr auto 1fr`; the taller half decides, content centred in each) with `style.edge = { start: notch 10, end: notch 10 }`; because a notch is centred on its side, the notch is exactly at the divider. Rows: order number, date | payment, item count (sum of quantities, "6 items"), total (bold).

#### stickyPlaceOrder in the frame
`DeviceView` has an empty slot (`.ac-sticky-host`, `data-part="sticky-host"`) between the scrolling body and the bottom region (above the bottom nav). The flow portals its bar there (React context `StickyHostContext`), so the bar is at the bottom of the SCREEN, the body shrinks above it and nothing scrolls under it. The bar carries `data-rid = the flow's node id`, so clicking it selects the flow (and hover works) exactly like a repeated instance; Edit and Preview both draw it. Without a frame (unit tests) the bar is `position: sticky; bottom: 0` at the end of the block.
Selection overlay: it follows the in-flow block, the bar is not outlined.

#### RTL, dark, languages
Logical properties only; the stepper, radios, bars and fill run from the start edge; amounts are isolated left-to-right; icons come from `Mi` (Material or Fluent by `theme.iconSet`); every colour is a theme token. The strings the new variants introduce have an Arabic table (`cartStrings`: Total, You save, Save for later, Have a promo code?, Payments are encrypted, Add new address, Order summary, Continue / Place order, swipe hints, empty state, success rows, fallback button labels). Prop texts (free-shipping message, button labels, title) stay what the author typed (registry defaults are English).

#### Where the canvas cannot match the engine / not verified
* Swipe actions of the list layout are only hinted; the quantity buttons in Preview change the number but not the line total or the totals (sample data is static).
* The checkout sample address form, gateways and shipping rates are placeholders; "Apply" / coupon sheet / terms link do nothing.
* No text-scale control exists in the designer: text scale 1.5 was not looked at (heights are not fixed except the 28 px step circles, the 6 px / 4 px bars and the 40-48 px fields).
* The Flutter engine was not available when this was written: nothing here was compared with it.

## 14. Flutter notes (cart, checkout, order success)
Bad input never throws: numbers are clamped, unknown enum values are the default, a malformed `freeShipping` is "no rule".

### Files
* Model: `lib/core/models/cart.dart` (`FreeShipping`, `Cart.freeShipping`, `Cart.lineSavings / couponSavings / savings`, `CartItem.saving`).
* Cart blocks (`lib/features/commerce/cart/`): `cart_items.dart` (`CartItemsView`, `CartLine`), `cart_free_shipping.dart` (new), `cart_totals.dart` (`CartTotalsView` variants + `CheckoutButtonView` bar), `cart_coupon.dart` (chip).
* Checkout (`.../checkout/`): `checkout_flow.dart` (options, `StickyPlaceBar`, `PlaceBarData`), `checkout_progress.dart` (new), `checkout_cards.dart` (new: payment / address cards), `checkout_summary.dart` (variants).
* Success (`.../orders/order_success.dart`): three looks + `EqualHalves` (the ticket's layout).
* Shared bits: `common/ui.dart` (`QtyControl`, `KeyValueRow.toneLabel`, `DashedLine`, `ReceiptRow`, `TotalActionBar`, `tabular`, `optFlag`), `strings.dart` (en + ar), `register.dart` (`cart.freeShipping` joins the commerce components: 11 now), `engine/app_icons.dart` (`payments`, `accountBalance`).
* Engine: `engine/screen/dock.dart` (new, the screen dock), hook in `engine/screen/screen_host.dart`, `engine/render/particles.dart` (`ConfettiBurst`, `confettiBurstAt`, `paintConfettiPiece` extracted from the looping painter, behaviour of `particles` unchanged), `engine/data/data_layer.dart` (cross-sells wait for the cart, see below). `edge_path.dart` is unchanged.
* Tests: `test/commerce/{cart_layouts,checkout_layouts}_test.dart`, `test/engine/cart_checkout_engine_test.dart` (+ additive helpers in `test/commerce/support/{fakes,harness}.dart`: `FakeWishlistController`, `CommerceEnv.wishlist / lastPlaced`, `FakeOrdersRepository.gate`, `cartFixture(extra:)`).
  Two older tests had to change because a component was added: `registry_coverage_test` (86 -> 87 components) and `orders_test` "registers all ... commerce components" (10 -> 11). Nothing else of the existing tests was edited.
* Walkthrough: `integration_test/cart_checkout_layouts_test.dart`: `tool/e2e/capture.sh <udid> build/cc_shots integration_test/cart_checkout_layouts_test.dart` (shots `cc-NN`). FAKE in-memory data: the real app shell and blocks, the release answered by an in-memory HTTP adapter (`apiAdapterProvider`), cart / auth / checkout / orders / account / wishlist providers replaced by the fakes of `test/commerce/support`. No site, no network.

### Fixed after the simulator walkthrough (each with a regression test)
* **`KeyValueRow` (the totals card, order details, success details) put every amount in the MIDDLE of the row**: an `Expanded` label next to a `Flexible` value splits the free space in two halves, the value is only as wide as its text. This was already so before the new layouts (the classic totals card on the live app looks the same). Now the label keeps its natural width (<= 62 %) and the value sits at the END of the rest (`ui.dart`, test "card rows: ... EVERY amount at the end of the row", LTR and RTL). This changes the look of the existing `card` totals and the classic order details (amounts now at the edge, as `textAlign: end` always intended); tell me if you want the old look back, it is one widget.
* The receipt totals row (`ReceiptRow`) had the same bug in another form (a `Flexible` label next to the `Expanded` leader) and left the amounts short of the edge: fixed the same way.
* RTL: a Latin saved address ("1 Market St, San Francisco ...") and a phone number were reordered inside Arabic text ("... US 1", "0100 555 415 1+"): address line and phone are wrapped in a first-strong isolate (`bidiIsolate`, U+2068 ... U+2069, `core/strings.dart`), so Latin stays left-to-right and an Arabic address stays right-to-left.
* The fake shopper was turned into a guest by the app's own `restore()` at boot (no tokens): the walkthrough's auth fake overrides `restore()`.
* Texts the registry gives as English defaults (`message` of the free-shipping block, `trackLabel`, `continueLabel`, ...) are NOT translated by the app: `n.text()` returns the registry default, so an Arabic app only shows Arabic there when the author typed `{en, ar}` (the walkthrough does). Built-in strings (`ct(...)`) are translated; the fallbacks in the builders only apply when the registry default is missing. Consider letting the engine prefer the built-in translation when a prop still equals its registry default (not done: would change every block).

### Rule for "absent" props (backwards compatibility)
The designer writes every registry default into the nodes it creates, so a prop is only ABSENT in releases built before these options existed. For those the app keeps today's look:
`checkout.flow.progress` absent = the older step header (labels beside every circle; `numbered` is the new look), `showTrustRow` absent = off (registry default is true), `cart.totals.showSavings` absent = no savings row (registry default true),
`order.success.trackLabel` absent = "View order" in `classic` (the new looks say "Track order"). `cart.items.showSavings` is the exception: absent = true (the struck price stays as it was, the caption is new).
One place decides each (`checkout_flow.dart` builder, `cart_totals.dart` builder, `order_success.dart`): flip the fallback there if you prefer registry defaults everywhere.

### cart.items
* `layout: cards`: every line in a surface card (radius `lg`, padding 12, 88 px image, 56 compact), 12 px apart, no dividers; swipe-to-remove still works on the card. Unknown layout = list.
* `quantityStyle` (`QtyControl`): `stepper` = the classic outlined pill; `pill` = a 36 px tonal pill (`surfaceAlt`, no border) with - count + (44 px to touch); `compact` = 26 px round outlined buttons around the count, no container (36 px to touch). All three keep the server-confirmed change, min / max / step, busy state.
* `showVariation` (default true) hides the "Size: M" line. `showSavings` (default true): the unit-price row ("$24.00 each", not in compact) keeps its crossed-out regular price; the caption "You save $X" = (regular - price) x qty (`CartItem.saving`) is success-coloured under the quantity row; in compact (no unit-price row) the crossed-out LINE price (regular x qty) sits beside the price. `false` removes both, the unit-price row stays.
* `moveToWishlist`: cards = a text button "Save for later" (heart); list = a swipe from the START side (the removal is the swipe from the END side; with `swipeToRemove` off only Save is offered) + a screen-reader custom action. It adds the product to the wishlist through the existing `wishlistProvider` and then removes the line (snackbar "X saved to your wishlist" + Undo = the line goes back into the cart; the wishlist entry stays). A product already on the wishlist is NOT toggled off. If the wishlist call fails the line stays and the error is toasted.
  Decision: no sign-in step. The app's wishlist is open to guests (device list merged at sign-in) and this action reuses its guest handling, so guests can save for later too.
* `empty` slot: `n.slot('empty')`; a non-empty (visible) slot is rendered instead of the built-in state when the cart is empty; no / hidden slot nodes = the built-in state.

### cart.freeShipping
`FreeShippingView` reads `cart.freeShipping`. Hidden (the node's style box is not even built, so a margin leaves no gap): empty cart, loading, no / malformed rule (threshold null, <= 0, non-map), qualified with `showWhenQualified` off, and `!qualified && remaining <= 0` (the "both" rule: never "Add $0.00 more").
Progress = `qualified ? 1 : clamp((threshold - remaining) / threshold)`, never from `totals.subtotal` (`FreeShipping.progress`); `remaining` is forced to 0 when `qualified`, clamped to 0..threshold otherwise. `{remaining}` / `{threshold}` = `cart.currency.format(...)` of those fields (isolated left-to-right inside RTL text).
Card = surface, radius `lg`, padding 12, icon 22 + text + 6 px bar; bar = icon 18 + text over the bar, no card. The track is `barColor` at 18 %, the fill animates 250 ms (none under reduced motion), qualified = `check_circle` in the success colour + `successMessage`, a full bar. Icon: `n.iconOf` (Material / Fluent by the release's icon set; absent = the truck; an explicitly empty icon draws none). One live-region semantics node (text + percentage).

### cart.totals / cart.checkoutButton / cart.coupon
* totals: `card` (today), `plain` (no surface), `receipt` (surface card, dotted 2 px leader, tabular figures, dashed divider above the total). The "You saved" row (label and amount in the success colour) follows the total, independent of `breakdown`, hidden at 0. savings = coupon discounts (`totals.discount`, else the sum of the coupons) + sale savings.
* checkoutButton `bar` (`TotalActionBar`): caption "Total" over the bold amount at the start, the button (label only, no total inside) at the end; `showTotal: false` = the button fills the bar. No own outer inset (the bottom region pads). Same disabled rules as the button. The amount scales down in a box of at most 46 % of the width.
* coupon `chip`: 44 px row (offer icon, bold "Have a promo code?", a 28 px tinted circle with +), no card, same sheet as `sheet`; applied coupons = the removable chips under it.

### checkout.flow
* `progress` (steps only): `numbered` = 28 px circles at the two ends of the row joined by 2 px lines (done = primary + check, current = primary + number, todo = surface-alt); the name of the CURRENT step under its circle (first: start edge, last: end edge, others centred); completed circles are taps back. `dots` = 8 px dots, the current one 22 px; `bar` = a 4 px bar at (step + 1) / steps, 250 ms; `none` = nothing (no gap). The "Step n of m: name" semantics label is the same as before.
* `paymentStyle: cards` (`PaymentCardTile`): radio at the start, a 40 px icon tile (the gateway's `icon` image when it sends one, else a glyph by id: cod = payments, bacs = bank, cheque = receipt, other = credit card), bold title, description (always shown, 2 lines unselected).
* `addressStyle: cards` applies to a signed-in shopper with saved addresses (everybody else: the form). A card per saved address (radio, label + "Default" pill, one-line address, phone) + a dashed "Add new address" card. The default address of the group (else the first) is chosen and fills the order; choosing another re-prices shipping like the old picker. "Add new address" reveals the form with company / street / city / state / postcode EMPTY (name, phone, email, country stay). While a card is chosen the form is hidden EXCEPT the required fields the address did not fill (they stay so the order can be completed) and any field the server rejected (a 422 reveals it). Billing and, with "ship to a different address", shipping each get their own cards. The old "Use a saved address" button is gone in cards mode.
* `stickyPlaceOrder`: see "Screen dock". The bar = total (caption + amount) at the start + "Continue" (steps) / "Place order" (+ lock) at the end; one request for a double tap, busy spinner while placing, same validation / idempotency / result handling (`_primaryPressed` calls the flow's own `_continue` / `_place`). The trust row stays in the flow.
* `density: compact`: page padding 8 (16), gaps 8 (12), section card padding 10 (14), payment / address cards 44 px high; touch targets stay >= 44.
* `showTrustRow`: lock + "Payments are encrypted" under the place-order action, last step only (single / accordion: always).

### Screen dock (new engine piece, `engine/screen/dock.dart`)
`stickyPlaceOrder` needs a bar fixed to the bottom of the SCREEN from a block that lives in the scrolling body. `ScreenHost` creates a `ScreenDock` ONLY for a screen whose body contains such a block (`nodeUsesDock`: `checkout.flow` with `stickyPlaceOrder: true`, own props or tablet override) and puts `DockedBottom(dock, below: bottom region)` into `Scaffold.bottomNavigationBar`, plus a `ScreenDockScope`. The flow hands over a `StickyPlaceBar` in a post-frame callback (only when its data - Continue / Place order, total, busy - changed) and takes it back when the order form goes away (loading, sign-in gate, error, empty cart, payment state) and on dispose.
* Layout: the Scaffold shrinks the body by the bar, so nothing scrolls under it; the dock stacks ABOVE the screen's own `bottom` region (which keeps the safe area); with no bottom region the dock applies `SafeArea(top: false)` itself. Container = page background + 1 px top border, padding 16 / 10.
* Keyboard: while `MediaQuery.viewInsets.bottom > 0` the dock draws nothing (the bar would sit on the keyboard and eat the room of the field being typed in); it comes back when the keyboard goes. (The bottom region keeps the Scaffold's usual behaviour: the keyboard covers it.)
* No dock around the block (a preview, a test): the bar is drawn in the flow in place of the button. A screen without the flag has no dock and is built exactly as before (test).
* Tablet-only override on a phone: the screen has a dock, the flow (phone props) keeps its in-flow button, the dock draws nothing (height 0).

### checkout.summary
`card` (today), `plain` (no surface), `bar` = one line "Order summary · $total" + chevron on a `surface` bar (radius `md`, >= 44 px) that expands to the lines. The bar ALWAYS starts collapsed (`collapsed` only applies to card / plain, which start open, as before).

### order.success
* `showTrackButton` / `showContinueButton` and the labels work in every look; Track needs a signed-in shopper and an id (guests cannot read orders), Continue goes home. Absent `trackLabel`: "View order" (classic, as today) / "Track order"; absent `continueLabel`: "Continue shopping".
* `celebration`: the check disc (96, scale in over 400 ms, easeOutBack) over a 300 px confetti layer behind the content from the top of the block (the same drawing / seeding as `particles`: `ParticleSet`, confetti, 40 pieces, `paintConfettiPiece`; seed = the node id). It plays ONCE, like the designer canvas: each piece waits `phase x 0.5 s`, falls (ease-in, 2.2 - 4.4 s) while it drifts and turns, and is gone (5 s in all); no loop, nothing left running (a test pumps to idle). Reduced motion: the check is at full size at once and the pieces are a static scatter (no ticker). `confettiBurstAt` / `confettiScatterAt` are pure and unit tested.
  (The pieces fall from the top, in the designer and in the app, so both look alike.)
* `receipt`: check (72), title and message above; then the ticket = surface, radius `lg`, `style.edge` notch (size 10) on the start and end sides through the engine's `EdgeClipper` (unchanged); `EqualHalves` lays out `1fr auto 1fr`: both halves get the height of the taller one (content centred), so the notches in the middle of the sides are exactly on the dashed divider. Top half: order number, date. Bottom half: payment, item count (sum of quantities, plural), a rule, the total in bold. Then the buttons. Loading = skeleton rows in both halves, an error = the retry row instead of the ticket, `showDetails: false` = no ticket.

### Cross-sells wait for the cart
`specFromSource` returns null for a `crossSells` source when it gets no cart product ids (`cartProductIds` empty = the cart has not loaded yet, or it is empty): no request, nothing cached under the empty-scope key `|`. `sourceSpec` (blocks) and `_prefetch` (screen host) already pass the ids of `cartProvider`'s loaded value, so the rail requests as soon as the cart arrives; the ids stay in the cache key (`scopeKey`), so another cart = another key. An empty loaded cart asks nothing either. Tests: `cart_checkout_engine_test.dart` group "crossSells sources wait for the app's own cart".

### Decisions where the rules above leave room
* Save for later without sign-in (above). Receipt totals on a card. `bar` summary ignores `collapsed`. Pill quantity = tonal pill, not a boxed stepper.
* Savings use the cart's own currency descriptor (`cart.currency.format`), not server strings, because only minor units exist for them.
* `FreeShipping` is parsed in the model, so every cart response (GET, mutations, checkout info, merge) carries it.

### How to run
`cd app && flutter test` (everything), `flutter analyze` (clean). Walkthrough: `tool/e2e/capture.sh <udid> build/cc_shots integration_test/cart_checkout_layouts_test.dart` (iPhone simulator; `xcrun simctl list devices booted`; ~4 minutes, 30 shots `cc-01 .. cc-46`: cart cards / scrolled / saved for later / coupon sheet / classic list / designed empty cart, checkout steps 1-3 with address cards, new-address form, payment cards, trust row, sticky bar, success classic / celebration (1.5 s, 2.1 s, done) / receipt, then the cart, checkout, receipt and celebration again in dark mode and in Arabic (RTL)). "E2E-MISSING-COUNT:0" and no overflow in the log of the last run.

### Not verified
Android, a physical device, tablets (only widget tests at 820 / 834 px wide), the keyboard on the simulator (no software keyboard in the run: covered by widget tests with `viewInsets`), the gateway `icon` image path (network image not loaded in tests), real payment gateways, a live site (the whole walkthrough is fake data), VoiceOver / TalkBack (semantics are asserted in tests only).

## 15. Template notes (what ships)
### What ships (13 new templates, all generated)

Screens (`screenKind` = the system kind, so applying one replaces that screen and keeps its address):

| id | title | kind | thumbnail |
|---|---|---|---|
| `cart-classic-buy-bar` | Cart — classic with buy bar | cart | `cc-thumb-cart-classic.jpg` |
| `cart-free-shipping-upsell` | Cart — free shipping & upsell | cart | `cc-thumb-cart-upsell.jpg` |
| `cart-minimal-quick` | Cart — minimal quick | cart | `cc-thumb-cart-minimal.jpg` |
| `cart-friendly-empty` | Cart — friendly empty state | cart | `cc-thumb-cart-empty.jpg` |
| `checkout-step-wizard` | Checkout — step wizard | checkout | `cc-thumb-checkout-wizard.jpg` |
| `checkout-one-page` | Checkout — one page | checkout | `cc-thumb-checkout-onepage.jpg` |
| `checkout-accordion-trust` | Checkout — accordion & trust | checkout | `cc-thumb-checkout-accordion.jpg` |
| `success-celebration` | Success — celebration | order-success | `cc-thumb-success-celebration.jpg` |
| `success-receipt` | Success — receipt | order-success | `cc-thumb-success-receipt.jpg` |

Sections:

| id | title | thumbnail |
|---|---|---|
| `free-shipping-progress` | Free shipping progress | `cc-thumb-sec-freeship.jpg` |
| `cart-cross-sells-rail` | Cart cross-sells rail | `cc-thumb-sec-rail.jpg` |
| `trust-payment-rows` | Trust & payment rows | `cc-thumb-sec-trust.jpg` |
| `empty-cart-state` | Empty cart state | `cc-thumb-sec-empty.jpg` |

Everything is themed through tokens (no colour literal in any template), every visible text is `{en, ar}`, no artwork besides the generated 480x300
thumbnails (<= 20 KB each), no fixed dates, no brand names (payment methods are generic text chips: Cards, Wallets, Cash on delivery, Bank transfer).

#### What each one is made of

* **Cart (all four)**: app bar "Your cart" with `showBack: true` (the engine ignores it on a tab root, so it only adds the back button when the cart is pushed,
  e.g. from the cart icon; the old system cart has `showBack: false`, which leaves a pushed cart without a back button). Bottom region = the checkout bar
  (`cart.checkoutButton` variant `bar`, label "Checkout", `showTotal: true`) with `visible: {var: cart.count, op: gt, value: 0}` on the REGION, so an empty cart does not end
  in a disabled bar (the designer draws it dashed with "Hidden: cart.count gt 0"; the engine honours `visible` on the bottom region, `screen_host.dart`).
  * classic: `cart.items` list + stepper (swipe to remove), `cart.coupon` chip, `cart.shipping`, `cart.totals` card.
  * free shipping & upsell: `cart.freeShipping` card (copy "free shipping"; in quick-delivery "free delivery" + `delivery_dining`), `cart.items` cards + pill, cross-sells rail
    (`section` "You might also need" > `product.list` `crossSells: true`, carousel 148 px, `product.card` vertical without rating / heart), `cart.coupon` chip, `cart.totals` receipt (+ savings).
  * minimal quick: `cart.freeShipping` bar, `cart.items` compact + compact quantity (`showVariation: false`), `cart.coupon` chip, `cart.totals` plain. No rail (one screen for a long basket).
  * friendly empty: `cart.items` with `slots.empty = [column]` (two nested discs with a `shopping_bag` icon via style only, headline, text, pill button "Start shopping" -> navigate `search`, rail of
    popular products), then `cart.coupon` chip, `cart.shipping`, `cart.totals` card for the case with lines.
* **Checkout**: region padding 16/8 as the system screen.
  * wizard: `checkout.summary` bar (`collapsed: true`) then `checkout.flow` steps, `progress: numbered`, `paymentStyle: cards`, `addressStyle: cards`, `stickyPlaceOrder: true`, `density: comfortable`, `showTrustRow: true`.
  * one page: `checkout.summary` plain, `checkout.flow` single, `density: compact`, list payment, form address, `showTrustRow: true`.
  * accordion & trust: `checkout.summary` card (`collapsed: true`), `checkout.flow` accordion, list payment, `addressStyle: cards`, `showTrustRow: false` (the trust section replaces the caption), then
    the `trust-payment-rows` column (info.rows list x3 on a soft card + "We accept" chips).
  All keep `guestCheckout: true`, `orderNotes: true`, `termsPage: terms`.
* **Success**: app bar "Thank you" (no back), params `id` (int, required), `order.success` with explicit title / message / `trackLabel` / `continueLabel` (EN + AR), `showDetails`, track + continue on.
  celebration adds the popular-products rail under the buttons; receipt is the ticket only.
* **Sections**: `free-shipping-progress` = one `cart.freeShipping` card; `cart-cross-sells-rail` = the rail section; `trust-payment-rows` = a column (info.rows + chips);
  `empty-cart-state` = the same single column as the `empty` slot content, with `visible: {cart.count eq 0}` on its root so that, appended to the page body instead of dropped into the slot
  (the Templates panel "append" and the Sections tab insert at the end of the body, not into a slot), it only shows while the cart is empty.

### quick-delivery wiring

`quick-delivery.json`: the `cart` screen is `cc_cart_upsell_screen('delivery')` (free shipping & upsell with "free delivery" copy), `checkout` is the one page screen, `order-success` is the celebration.
They are built last in `qd_write_app` and take over the id of the system screen they replace (like the compact product page), so no other id in the app changed. With the QD theme applied in the
designer, the upsell cart (warm surface cards, green progress, green checkout bar) fits the app better than minimal (the app already has compact cards and rails and delivery thresholds matter in
quick commerce). Verified byte-for-byte: only `apps/quick-delivery.json` differs from the previous output among the existing templates (description sentence + the three screens).
The other apps (starter, fashion, grocery, electronics) and the old system cart / checkout / success are untouched (tested: none of the new options appear in them).

### How to regenerate / test

The template JSON files in `addons/taqnix_appcanvas/static/templates/` of this repository are copies of the files that the generator of the original product wrote (`tests/php/templates_build.php` in that product's source; section "cart, checkout and order-success layouts",
`cc_*` builders, and the thumbnails `assets/templates/cc-thumb-*.jpg`); this repository does not contain the generator, see `docs/TEMPLATES.md`. The checks that cover them here: the addon test `test_templates.py` (every app template validates with zero errors, artwork files exist, ids are regenerated),
`tests/py/test_icons.py` (icons used by the shipped templates exist), the differential test (`tests/py/test_differential.py`, the reference versions of these templates give the same validator and compiler answers in Python as in PHP) and the Flutter template smoke test.

### Seen in the designer (run on its sample data)

All nine screens and the four sections render with the new canvas renderers (variants chip / bar / receipt, pill, numbered progress, address cards, celebration confetti, receipt notches, the `empty` slot, the dashed
"Hidden: cart.count gt 0" bottom bar). Observations about the designer canvas:
* In the designer canvas the blocks sit flush (the free shipping card touches the first line card, shipping card touches the totals card, the "Swipe left on an item to remove it" hint sits tight against the rail heading). The Flutter
  blocks add `vertical: 8` themselves (`cart_totals.dart`, `cart_coupon.dart`, `cart_shipping.dart`, `cart_free_shipping.dart`), so the templates add no margins.
* With "Empty" cart preview the canvas still draws coupon, shipping and totals (with $0.00) under the empty state; the Flutter blocks return `SizedBox.shrink()` for an empty cart.
* `storefront` (button icon of the empty state) renders as a small calculator-like glyph in the canvas icon font at 20 px (fine in the Material font in the app, but worth a look).

### Not verified / open

* The templates were validated by the validator and compiler (Python, and PHP in the original product) and looked at in the designer; the cart, checkout and order-success screens were rendered by the Flutter template smoke test with fake data. They were not walked on a device or simulator against a live Odoo store.
* `stickyPlaceOrder` + bottom space: the wizard uses the normal region padding. The designer reserves space under the content for the fixed bar; the engine's block is assumed to do the same, so the templates add no extra bottom padding.
* The checkout step count depends on the cart (`address`, `shipping` only when the cart needs shipping, `payment`): the template descriptions say "numbered steps (address, shipping, payment)".
* `cart.count` as a screen-level condition relies on the app's global scope (`cart` = count / total), which exists in `global_scope.dart`; the designer evaluates it with its sample cart.

### Registry / contract observations

* No registry gap blocked a template. Everything used validates with zero warnings.
* `chip` is `interactive: true` but has no way to be a purely decorative label; the "We accept" payment chips have no action, so a tap target / ripple on them would be wrong. If the engine draws a ripple only
  when `action` is set this is fine; otherwise a `badge`-like static chip variant (or `chip.action` absent = static) should be stated in the contract.
* `cart.freeShipping` has no `needs` / scope, so the validator accepts it on any screen (it reads the global cart): fine, the section can be dropped on home too; the contract could say so.
* The contract says `stickyPlaceOrder` replaces the in-flow primary button; the one-page and accordion templates deliberately keep it off, the wizard on.
* Contract nit: section 8 lists `showDetails` as unchanged; the templates set it explicitly to `true` for both variants (receipt without details would have an empty ticket).

## 16. Design decisions
* Free shipping progress comes from `threshold` / `remaining` / `qualified`, never from `totals.subtotal`; hidden when `!qualified && remaining == 0` (§2 follows this).
* `checkout.summary` `bar` always starts collapsed; `collapsed` applies to card / plain only (registry `when`, designer and app agree).
* The receipt ticket is two equal-height halves around the dashed divider so the `style.edge` notch (centred on a side) sits on the divider.
* `cart.items` swipe: from the START side = Save for later, from the END side = Remove; Save for later needs no sign-in (the app's wishlist is open to guests).
* `cart.items.showSavings`: the “$24.00 each” row stays as today; only the crossed-out price and the “You save” caption depend on it (default true = today's look).
* A palette tile icon for `cart.freeShipping` is `delivery_dining` (the `icon` prop default stays `local_shipping`).
* The app's new engine piece `engine/screen/dock.dart` carries the fixed Place order bar; screens without `stickyPlaceOrder` are built exactly as before.
* Fixed on the way: `KeyValueRow` now puts amounts at the end of the row (was in the middle; changes the existing classic totals card and order details), address lines and phones in Arabic are bidi-isolated, the checked radio in the Fluent icon style draws filled.
* Known gaps: registry English defaults (free-shipping `message`, `trackLabel` …) are not translated by the app unless the author typed `{en, ar}`; text scale 1.5 not looked at in the designer; Android, devices, tablets (widget tests only) and VoiceOver / TalkBack not verified; the cart/checkout/success flows were walked on a simulator with FAKE data, not against a live store.
