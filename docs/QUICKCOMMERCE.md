# Quick-commerce page designs

A themed, promo-heavy home like the quick-delivery apps: festive header with a **scalloped edge and falling snow**, a delivery
promise + address line with round icon buttons, a search bar with **rotating hints**, **icon-over-label category tabs with a "New" badge**,
a sale banner, a **mosaic of tiles with discount pills and product shelves**, **ticket-style promo strips**, an offer bar above a
**floating pill bottom bar with a round action button** beside it. Everything is registry-driven (`schema/registry.src.mjs`): the
designer inspector, the Python validator and the Flutter engine all read the same definitions. Naming of brands, logos and artwork
from any real app is NOT reproduced: the templates use their own copy and imagery.

Contract for the web side (addon + designer) and the Flutter side. All new props are optional; designs without them render exactly as
before.

## 1. `style.edge` — shaped edges (any component)

```ts
style.edge = { top?: EdgeShape, bottom?: EdgeShape, start?: EdgeShape, end?: EdgeShape }          // schema/types.ts
EdgeShape  = { shape: 'scallop'|'wave'|'zigzag'|'curve'|'slant'|'notch', size?: number /*px depth, 4..48, default 12*/,
               step?: number /*px width of one repeat, 4..160; default 2*size (scallop, zigzag), 4*size (wave)*/, invert?: boolean }
```
The node's painted box is **clipped** along the edge band (the outermost `size` px): background, border, content and shadow are all clipped
(no shadow/border is drawn along a shaped edge). Layout size never changes. `start/end` are the logical left/right (mirrored in RTL).
Geometry (bottom edge, box h tall; mirror for the other sides; `x` along the edge, `s` = step, `d` = size):
* **scallop**: a row of semicircle-like bumps (ellipse arcs s wide, d deep) bulging OUTWARD, valleys at `h-d`. `invert`: the arcs are bitten INTO the box (stamp/ticket edge).
* **wave**: sine, amplitude d/2, wavelength s, centred on `h - d/2`; `invert` flips the phase.
* **zigzag**: triangle wave of amplitude d, period s; `invert` flips the phase.
* **curve**: one elliptical arc across the full width: sides at `h-d`, centre at `h` (convex). `invert`: centre at `h-d`, sides at `h` (concave bowl).
* **slant**: straight diagonal from `h-d` at the start side to `h` at the end side; `invert` flips direction.
* **notch**: ONE semicircular cut-out of radius `size` centred on the middle of that side (the ticket-stub notch). `step`/`invert` ignored.
The first bump/period starts at the start side; the last one is cropped. Sides without an edge stay straight; corners keep `style.radius`.
Validator: each side an object with a known `shape`; `size` 4..48, `step` 4..160, `invert` boolean; unknown keys are errors; max 4 sides.

## 2. `particles` (Content): falling decor
Props: `effect` snow|confetti|sparkle|hearts|bubbles (default snow), `density` 5..80 (30), `size` 2..24 px (6), `speed` 0.3..3 (1), `color` (#FFFFFF).
A non-interactive overlay that fills its parent (put it in a Stack; if it has no explicit size it fills the stack). Never intercepts taps.
Deterministic layout seeded by the node id (designer and app look alike); at most `density` particles; animation stops when off screen and
when the OS "reduce motion" setting is on (then a static scatter is drawn). Drawn with simple shapes, no assets.

## 3. `search.bar`
New props: `placeholders` (list of `{id, text}`, max 8), `rotateSeconds` 1..10 (3), `rotateAnimation` slide|fade (slide).
With ≥ 2 hints the placeholder cycles through them every `rotateSeconds` (old text slides up out, new slides in; fade crossfades; 250 ms);
with 1 hint it is static; with none the existing `placeholder` is used. The block is a button that opens the search screen: it takes no typed text.
`voice` and `scan` are **ignored**: the app draws no voice-search or barcode-scanner button (and neither does the designer canvas). They stay in the
registry as hidden props (`hidden: true`, so the inspector does not offer them) only so older designs and a few templates that stored `voice: true`
still validate without warnings.

## 4. `tabs` / `tab.panel`
`tabs`: `iconPosition` start|top (start) — `top` stacks the icon above the label; `indicatorThickness` 1..6 px (2); `showDivider` (true).
`tab.panel`: `activeIcon` (icon when selected), `badge` (text pill on the tab, top-end of the icon/label), `badgeColor` (#FFFFFF), `badgeBackground` ($sale).
Scrollable tab bars keep working with badges; the selected tab's label is bold.

## 5. `promo.grid`
Tile (`cells[]`) new fields: `subtitle`, `badge` (pill text), `badgeColor` (#FFFFFF), `badgeBackground` ($sale), `background` (tile colour), `textColor`
(overrides the grid's), `titleAlign` start|center|end (start), `images` (list of `{id,image}`, max 3). Grid: `cellRadius` 0..48 (empty = the theme's medium radius, the classic look).
Tile anatomy (all inside a clipped rounded box): tile colour → `image` as full-bleed cover → the pill, INSIDE the tile at the top, centred
horizontally, 8 px from the top edge → the title (+ subtitle) block under the pill, aligned by `titleAlign` → `images` side by side along the
bottom, each `contain`-fitted at 55 % of the tile height and overlapping its neighbour by 12 % of its width. The tile's own `textColor` wins over the grid's.
Layout `1-4` (one tall tile + four) is the quick-commerce mosaic.

## 6. Bottom bar: floating pill + round action
`theme.components.bottomNav.radius` (0..48, default 22): corner radius of the FLOATING bar (pill = 48). `navigation.trailingAction`
(`{icon?, image?, label?, background?, color?, size? (40..72, default 56), action?, visible?}`): a round button drawn to the end of the
floating bar in the same row (the bar shrinks by `size + 12` px); ignored unless `bottomNav.floating`; shadow like the bar. Designer: Navigation
panel group "Round action button"; canvas and app draw it.

## 7. `screen.edgeToEdge`
Boolean (default false). When true the body is not inset by the status bar: the FIRST body child keeps painting its background to the very top and
its content is pushed down by the status-bar height (designer canvas simulates a 44 px bar; app uses MediaQuery top padding). With an app bar
`hidden` or `transparent` this lets a themed header run under the status bar.

## 8. `announcement`
New props: `subtitle` (second, smaller line), `align` center|start (center: the existing look; the quick-delivery template sets start). Bar height grows with the second line.

## 9. `location.bar` (Marketing)
Props: `eyebrow` (small line, "Delivery in"), `title` (large headline, "10 minutes"), `address` (line with an optional dropdown arrow), `showCaret`,
`color`, `onAddress` (action on tapping the address row, e.g. navigate to `addresses`), `trailing` (≤ 3 `{id, icon, label, badge, action}` icon buttons),
`trailingStyle` circle|plain, `trailingBackground` (#FFFFFF), `trailingColor`. Layout: a Row — column (eyebrow caption / headline `displayMedium` / address row)
then the trailing buttons (44 px circles; `badge` text is drawn as a small pill under the icon).

## 10. Templates
`quick-delivery` app (festive scalloped header with snow, location header, rotating search, icon-top category tabs, sale banner, 1-4 promo mosaic with pills,
ticket promo strips, product rails, offer bar in the bottom region, floating pill nav with a round action), plus screen/section templates for each pattern.
Template images are generated artwork or crops of the demo illustrations (the illustrations are drawn with `tools/demo-art`, which is in this repository; the generator of the template pictures is not); no third-party photographs or brand assets.
The quick-delivery home (app + `home-quick-delivery` screen template) pins two blocks (section 12): the search bar (`style.sticky`, solid `stickyBackground` `$secondary`, the pill itself is `$surfaceAlt` so the bar must not be) and the category tab bar (`tabs.stickyBar`, `stickyBackground` `$background`). The section templates (`delivery-header`, `category-tabs-icons`) pin nothing, so a section dropped on a busy page never pins by itself; turn it on in the inspector.

## 12. Pinned (sticky) blocks
New universal style fields: `style.sticky` (boolean, default false) and `style.stickyBackground` (Fill, optional); new prop `tabs.stickyBar` (boolean, default false).
Semantics (the app and the designer's Preview mode must agree):
* **Pin line**: the top of the scroll area: just below the status bar, or below a visible app bar. With `screen.edgeToEdge` and a hidden app bar the pin line is below the status-bar strip.
* **`style.sticky`** on ANY node (at any depth, e.g. a search bar inside a header stack): when the node's in-flow top has scrolled above the pin line, a pinned copy of the node is drawn at the pin line, full screen width, over the scrolling content. It stays pinned until the in-flow node is back below the pin line (it never "releases" at the bottom: it is for blocks that should stay reachable for the rest of the screen).
* **`tabs.stickyBar`**: only the tab BAR is pinned (not the panels): the pinned bar is shown while the `tabs` node's top is above the pin line and its bottom is still below the pin line + bar height; as the end of the tabs approaches the bar is pushed up with it (iOS section-header behaviour); the selection is shared with the in-flow bar (one source of truth).
* **Stacking**: pinned blocks stack downward in document order, each below the previous pinned one. At most 3 pinned items per screen; the validator warns beyond that (code `too_many_sticky`) and the app ignores the extras (document order, first 3 win).
* **Look of the pinned copy**: it paints `style.stickyBackground`, else the node's own solid `background`, else the page background (screen background, else theme background), so content never shows through; a 1 px divider (theme border colour) and a soft shadow (elevation `sm`) fade in over 120 ms when it pins and out when it releases. Padding/margins of the node apply as in flow; `style.edge`, radius and clip are NOT applied to the pinned copy (a flat bar).
* **In-flow node**: keeps its layout space and stays painted; when it is pinned it is scrolled out of the viewport at the pin line, so the pinned copy never overlaps it and nothing jumps.
* **State**: the pinned copy is the same node rendered a second time: it must share state that matters (tab selection), and its semantics are excluded (one announcement). Rotating search hints and similar animations may run independently.
* **Edit mode (designer)**: no pinning while editing (selection, drag and hit-testing keep working on the real node); sticky nodes show a small "pinned" pill on the canvas and in the Layers panel, and Preview mode simulates the pinning inside the phone frame's scroll area.
* **Not supported**: sticky inside horizontally scrolling lists or tab panels' own nested scrollers (ignored); sticky inside `data.scope` repeaters (ignored).
* Validator: `style.sticky` boolean, `style.stickyBackground` a valid Fill (same rules as `background`), `tabs.stickyBar` boolean; warning `too_many_sticky` when more than 3 pinned items (sticky nodes + tabs with stickyBar) exist on one screen; warning `sticky_ignored` for a sticky node inside a repeater/scroller (documented).

### Designer notes (sticky)
Reference implementation: `designer/src/canvas/renderer/pin-logic.ts` (pure, unit-tested), `pin-controller.ts` (scroll listener), `pin.tsx`. The engine should match these choices:
* **`computePinned(items, pinLine, max = 3) -> [{id, y, pushOffset}]`** is the one measurement function (nodes and tab bars). `items` are the screen's pinned blocks in document order with `top` (in-flow top relative to the top of the scroll area, scroll applied: negative = above), `height` and, for a tab bar, `bottomLimit` (bottom of the whole `tabs` node). Only the first `max` items are eligible (the rest are ignored for good). `cursor = pinLine`; per item: skip if `height <= 0` or `top >= cursor - 0.5` (half a pixel of hysteresis: a block sitting exactly on its slot is not pinned); with `bottomLimit`: skip if `bottomLimit <= cursor`, else `push = max(0, cursor + height - bottomLimit)`; emit `{y: cursor - push, pushOffset: push}` and `cursor += height - push`. So slots stack downward from the pin line, a pushed-up bar frees the room under it for the next pinned block, and a bar whose tabs ended under the stack drops out.
* **What is measured**: `top` is the top of the node's MARGIN box (the copy keeps the node's margins, so margin boxes coincide at the slot); `height` is the margin-box height (the mounted copy's height once it exists). For `tabs.stickyBar` the item is the tab BAR (its top, its height) and `bottomLimit` is the bottom of the tabs node, so nothing jumps even when the tabs node has its own padding. A `style.sticky` first body child under `screen.edgeToEdge` counts from BELOW the status strip (its top plus the 44 px inset), otherwise it would be "above the pin line" at scroll position 0.
* **Pin line** (px from the top of the scroll area): `0` under a normal app bar, `44` (status strip) when the screen is edge-to-edge (hidden / transparent app bar), plus `56` when the app bar is `transparent` (it floats over the body, so the pinned blocks start below its buttons).
* **Copy**: full screen width, drawn over the content in a layer that starts at the pin line and clips there. Background = `stickyBackground`, else the node's own solid (colour string) `background`, else the screen background, else the theme background (the whole copy surface, margins included; the node itself also paints `stickyBackground` instead of its own background). The node renders as usual minus `edge`, `radius`, `clip`, `sticky` and without the edge-to-edge status inset; padding and margin stay. Divider = `0 1px 0 <border>` + elevation `sm`, drawn by an element at the copy's bottom edge. The copy fades in and out over 120 ms (opacity) when it pins / releases (it then lingers 120 ms, still on its slot while the in-flow block moves back). Earlier pinned blocks paint above later ones, so a bar pushed up slides UNDER the stack. `aria-hidden` on the copy; nothing inside it pins again.
* **Shared state**: the copy is a second render of the same node from the same component (a React portal), so every context applies (data scope, tabs selection...). The tab bar copy is rendered by the `tabs` component itself, so the in-flow bar and the pinned bar share the one `selected` state; its horizontal padding / margin are the tabs node's. A scrollable pinned bar starts at the in-flow bar's scroll offset.
* **Ignored** (the copy is never made, the inspector says "Pinning is ignored inside lists and horizontal scrollers."): inside any node with item slots (`product.list`, `category.list`, `review.list`, `post.list`, `catalog.browser`) or a `data.scope`, inside a `scroller` or a `carousel`, and in the bottom bar / floating layer (they do not scroll). `tabs` with `stickyBar` pins only the bar even when `style.sticky` is also set. The 4th and later pinned blocks of a screen are ignored (the pill and Layers icon turn grey).
* **Cost**: one passive scroll listener on the scroll area (+ ResizeObserver); measurement is one `requestAnimationFrame` per frame (reads first, then writes: copies are moved with a `transform`); React is told only when the SET of pinned blocks changes. Rects are divided by the canvas zoom.
* **Editor**: Edit mode never pins. The overlay (outside the rendered output) draws a "Pinned" pill at the top-end of each pinned node's box (clamped to the part inside the phone's screen; "Pin ignored" in grey where it has no effect), the Layers row gets a pin icon, `style.stickyBackground` is only editable while `style.sticky` (or `tabs.stickyBar`) is on.

## 11. Where the feature lives
Python library and registry tests, designer, Flutter engine, templates. Every registry entry of this feature has: validator coverage, designer inspector and canvas
rendering, an engine builder, and tests. `registry.json` is regenerated with `node schema/registry.src.mjs`.

### Designer notes (what the canvas does; the engine should match)
* **style.edge** (`designer/src/canvas/renderer/edge.ts`, unit-tested): logical X runs start->end, Y top->bottom, RTL mirrors X last. `inset(x)` = how far the boundary is pulled in from the outer line (bottom y = h - inset, top y = inset, start x = inset(y), end x = w - inset(y)); top/bottom run start->end, start/end run top->bottom. scallop `d(1 - sqrt(1-u^2))`, `u = (x mod s - s/2)/(s/2)` (valley at k*s, apex half a step later; invert = `d*sqrt(1-u^2)`); wave `(d/2)(1 - sin(2*pi*x/s))` (outward first; invert flips the sign); zigzag `d(1 - t)`, `t = 1 - |2*frac(x/s) - 1|` (valley first; invert `d*t`); curve = one scallop over the whole side; slant `d(1 - x/len)` (deepest at the start; invert `d*x/len`); notch `sqrt(r^2 - (x - len/2)^2)`, r = size. Defaults/clamps: size 4..48 (12), step 4..160 (2*size, wave 4*size, from the REQUESTED size, clamped), depth also capped at half the perpendicular dimension (notch radius also at half its side). The outline is traced clockwise (top, end, bottom, start); unshaped corners are box corners, where two shaped sides meet their profiles are joined by a straight chamfer. `style.radius` is not in the path: the element keeps its border-radius and the clip intersects it. The canvas uses `clip-path: path()`, so border and shadow along a shaped edge disappear.
* **particles**: FNV-1a (32 bit, UTF-16 units of the node id) seeds mulberry32; per particle i the generator is drawn 8 times: x, y0, scale, phase, duration, sway, rotation, opacity (`particles-layout.ts`, values pinned in tests). Size = `size * (0.6..1.4)`, loop = `(7..14 s) / speed`, sway +-24 px, opacity 0.55..1; snow falls (soft dot), confetti falls and spins (rect, height 0.45*w), hearts fall, bubbles rise (ring), sparkle twinkles in place (4-point star); all in `color`. Static scatter (reduced motion) = the particle at `y0 * height`.
* **search.bar** rotates in preview, and in the editor only while the block is selected (otherwise the first hint); reduced motion swaps without animation. **tabs**: the divider belongs to the `underline` variant (the only one that had it), the selected label is weight 700, the badge sits at the top-end of the icon (icon on top) or of the label. **announcement**: default `align` stays `center` (the existing look); only `start` aligns to the start.
* **promo.grid**: a tile with none of the new fields keeps the old look (scrim, title at the bottom). Otherwise: pill top-centre 8 px (padding 3x8, 11 px bold), title/subtitle block under it, shelf of up to 3 images `contain`-fitted, height 55 % of the tile, each `100/(n - 0.12(n-1))` % wide, overlapping 12 %. **location.bar**: the badge pill is `$sale` with white 9 px bold text inside the 44 px circle, under a 19 px icon; circles carry a `0 1px 4px` soft shadow.
* **Round action button**: default 56 px circle, background `$primary` and icon `$onPrimary` (a custom background without colour picks black/white), icon `add` when neither icon nor image is set, shadow `0 8px 24px rgba(0,0,0,.14)` like the bar, gap 12 px; hidden in preview when `visible` is false (dimmed while editing). **screen.edgeToEdge** only acts with a hidden or clear app bar: the 44 px status bar floats over the body, the first body child gets 44 px extra top padding, the status text turns light/dark from that child's background, and a clear app bar's buttons start below the 44 px.
