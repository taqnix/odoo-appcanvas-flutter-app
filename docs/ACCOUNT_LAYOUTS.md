# Account page layouts

The Account tab used to be one fixed shape (a plain profile row, a menu card, settings). This adds the building blocks of the
polished account pages shoppers know from large apps (profile card or hero, stats, an order-status tracker, icon-tile shortcuts,
grouped settings with values) and five ready-made screen layouts. Everything is registry-driven (`schema/registry.src.mjs`);
designs that do not use the new options render exactly as before.

## 1. `account.header` — new layouts
New props: `variant` row | card | hero | centered | compact [row = today's look], `avatarSize` (40..120 px; empty = the layout's own), `avatarShape`
circle | rounded [circle], `textColor` (empty = automatic: light text on dark/coloured backgrounds, theme text otherwise), `greeting` (translatable;
`{name}` = first name, else the full name, else removed with its separator), `showMemberSince` + `memberSinceLabel` ([“Member since {date}”]; `{date}` =
the account's registration date formatted for the locale, e.g. “March 2024”; hidden when unknown), `showEditButton` + `editLabel` (opens the `profile`
screen), `guestButtons` + `signInLabel` + `registerLabel` (two buttons for guests that open the login / register screens).
Anatomy per variant (the node's own `style` supplies background, padding, radius, shadow):
* **row** (default): avatar 56 + greeting/name/email in a row, exactly as today (no edit button unless enabled; the trailing edit button is a 40 px text-less icon button `edit`).
* **card**: the row inside a card (surface colour, radius `lg`, elevation `sm`, padding 16) when the node has no background of its own; edit button at the end.
* **hero**: a colour panel: if the node has no background the theme primary → primary-dark gradient; avatar 88 (ring 3 px white 60 %), greeting, name (headline), email, optional member-since pill; text colour automatic; edit button as a pill “Edit profile” under the text; bottom corners keep the node's radius.
* **centered**: avatar 96 centred, name (headline) and email centred under it, member-since caption, edit button as an outlined pill below.
* **compact**: avatar 40 + name (title) + email (caption) on one row, no card; for pages that put stats right below.
Guest state: every variant shows an avatar placeholder, the guest title (“Welcome”) and `loginPrompt`; with `guestButtons` the two buttons appear under the text (hero/card/centered/compact) and the whole row is no longer one big tap target; without them the row stays one tap target that opens sign-in (today's behaviour). No avatar when `showAvatar` is false; email hidden when `showEmail` is false.

## 2. `account.stats` (new, Account & catalog)
Props: `items` (1..4 of `{id, kind, label, icon, action}`; `kind` orders | wishlist | addresses | notifications | cart), `variant` divided | cards | plain [divided], `showIcons` [false], `hideForGuests` [true].
Standard label / icon / action per kind: orders “Orders” `receipt_long` → navigate `orders`; wishlist “Wishlist” `favorite_border` → `wishlist`; addresses “Addresses” `location_on` → `addresses`; notifications “Notifications” `notifications` → `notifications`; cart “In cart” `shopping_bag` → `cart`. Values: orders = `GET /me/summary` `orders.total`, wishlist = `wishlist`, addresses = `addresses`, notifications = `notifications.unread`, cart = the local cart item count. Rendering: equal-width cells; value in `headline` weight 700, label `caption` muted; `divided` = one surface row with 1 px vertical dividers; `cards` = separate surface-alt tiles (radius `md`, gap 8); `plain` = no surface. A value is shown as “–” while loading or when unavailable (never blocks the screen); counts above 99 show “99+”. A guest sees nothing when `hideForGuests`, otherwise zeros without a request.

## 3. `account.orderTracker` (new, Account & catalog)
Props: `title` [“My orders”], `showViewAll` [true] + `viewAllLabel` [“View all”], `steps` (2..6 of `{id, status, label, icon}`; `status` pending | processing | on-hold | completed | cancelled | refunded | failed), `variant` card | plain [card], `hideForGuests` [true].
Layout: optional header row (title in `title` weight, “View all” link with a chevron → navigate `orders`), then the steps evenly spaced: a 44 px circular icon (surface-alt tint, icon in theme text), the label (`caption`) under it, and a count badge (accent `$sale` pill, top-end of the icon circle, 1..99, “99+” above) when the step's count > 0. Tapping a step → navigate `orders` with params `{ "status": "<status>" }`; `card` wraps everything in a surface card (radius `lg`, elevation `sm`, padding 16), `plain` has no card. Counts come from `GET /me/summary` `orders.byStatus[status]` (missing = 0). While loading the badges are simply absent.

## 4. `menu.list`
New variant `tiles` (icon tiles in a grid): `columns` 2..4 [3, responsive], each tile = an icon area (with `iconStyle`), the label under it (max 2 lines), optional badge; tiles are equal width, surface-alt background, radius `md`, padding 12. New props for every variant: `iconStyle` plain | circle | rounded [plain] (circle/rounded = the icon sits on a tinted container: the row's `tint` at 14 % alpha, else the accent at 12 %), `dividers` [true] (card/plain/grouped).
New row fields: `value` (translatable text before the chevron), `badgeText` (a fixed pill), `tint` (icon colour), `destructive` (label and icon in the error colour, no chevron). Existing fields unchanged. In `tiles` the `subtitle` and `value` are not shown.

## 5. `GET /me/summary` (app API, requires the signed-in user like `/me`)
```
{ orders: { total: int, byStatus: { pending: int, processing: int, "on-hold": int, completed: int, cancelled: int, refunded: int, failed: int } },
  wishlist: int, addresses: int, notifications: { unread: int }, memberSince: "YYYY-MM-DD" | null }
```
Cheap and safe: counts only, no order data; the caller's own data only (nothing in the request selects the customer). The order counts are the derived status keys of the customer's listed orders (`services/order_status.py: summary_counts`, rule in `docs/ODOO_ORDER_STATUS.md`); there is no cache, the numbers are read on every call. `byStatus` always contains the seven keys and `total` equals their sum.

## 6. `orders` screen parameter
The `orders` system screen gets an optional string param `status` (one of the seven order status keys, or empty): `order.list` preselects the matching filter chip (and shows that filter even when `showStatusFilter` is false). Unknown values = all orders.

## 7. Templates
Screen templates for the `account` screen kind: **Account — classic profile** (card header, divided stats, grouped menu, settings), **Account — dashboard hero** (hero header, order tracker, 4-column icon tiles, promo banner, settings), **Account — centered minimal** (centered header, plain grouped rows with values, destructive sign-out), **Account — marketplace** (compact header, stats cards, order tracker, tiles grid, help rows), **Account — welcome & guest-friendly** (guests see benefits + sign-in/register buttons; members see header + tracker + menu; uses `visible` conditions on `user.loggedIn`). Sections: **Order tracker**, **Account stats**, **Quick actions (icon tiles)**, **Profile hero**. The `quick-delivery` app's Account tab uses the dashboard hero layout.

## 8. Where the feature lives
Addon (`/me/summary`, orders param, validator), designer (renderers with sample data, inspector), Flutter engine (blocks, summary repository/provider, orders param), templates. Every registry entry of this feature has validator coverage, designer canvas rendering with inspector editing, an engine builder and tests.

## 9. Designer notes (account)
Canvas renderers: `designer/src/canvas/renderer/account.tsx` (rules and sample numbers in `account-logic.ts`). Sample data lives in the renderers (no request): stats 12 / 5 / 3 / 2 (cart = the simulator's cart count), tracker badges 3 and 128 on the first two steps (the second draws the capped "99+"), member since "March 2024" in the canvas language.
* **Header**: a header with none of the new options (variant `row`, no size / shape / colour / greeting / member-since / edit / guest buttons) is drawn exactly as before (60 px avatar, counts line, decorative pencil, tinted guest card). Any new option switches to the contract anatomy. Avatars are initials on a tinted disc (primary 14 %), as the app draws a customer without a photo. `card` draws its card on an inner element, so the node's own padding is the gutter around it; `hero` paints the panel on the node itself (primary → 30 % darker primary gradient, top corners square when the radius is a number). Automatic text colour = white or the theme text, whichever reads better on the node's (sampled) background; secondary lines use the same colour at 80 %.
* **Stats / tracker**: `hideForGuests` (default) draws nothing in Preview and a dashed "Hidden for guests" strip in Edit (so the block stays selectable). A guest whose block is not hidden sees zeros (stats) and no badges (tracker), per section 2 (not "–"). A step without label or icon uses the standard ones of its status: To pay / Processing / On hold / Completed / Cancelled / Refunded / Failed, icons `payments`, `inventory_2`, `pause_circle_outline`, `verified`, `cancel`, `assignment_return`, `error_outline`.
* **menu.list**: `iconStyle` unset keeps today's tinted 34 px square; once the prop is stored (a block added from the palette carries the registry default `plain`) it follows the contract (`plain` = bare icon, `circle` / `rounded` = 36 px tinted container). Tiles use `plain` icons at 28 px or a 44 px container. `dividers` has no effect on `grouped` (its rows are separate surfaces). A fixed `badgeText` wins over a count `badge`.
* **Preview as Member / Guest**: a segmented control on the canvas while editing a screen that holds an account block (or while the preview is a guest); it writes the simulator's `loggedIn` (the Preview "Simulate" popover has the same switch).
* **Inspector / palette**: generated from the registry. Stats items and tracker steps without a label are named by their `kind` / `status`. A second `account.header` on a screen gets an info line in the inspector and a palette tooltip.
* **Local health checks** (same codes and node ids as the server, so the health panel merges them): `multiple_account_headers` (one per screen, at the second header in page order) and `duplicate_tracker_status` (one per tracker, at the tracker; a step without status counts as `processing`).
