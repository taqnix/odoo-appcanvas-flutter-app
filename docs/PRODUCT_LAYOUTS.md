# Product detail page layouts

The product screen was one shape: a carousel/thumbs/grid gallery and a stack of blocks. This adds the pieces of the polished product pages
shoppers know from large apps and five ready-made screen layouts. Registry-driven (`schema/registry.src.mjs`); screens that use none of the new
options render exactly as before.

## 1. `product.gallery`
New `layout` values and props (existing values and defaults unchanged):
* `peek`: a horizontal pager; the active page is 88 % of the width, the next page peeks in from the end side (gap `gap`, default 8); snaps; `indicator` (dots | number | none) applies; `aspectRatio` applies per page.
* `rail`: a vertical rail of up to 5 thumbnails (64 px squares, `gap`) on the START side and one large image (the selected one) filling the rest; the selected thumb has a 2 px accent border; tap = select; the rail scrolls if more than fit; RTL mirrors it to the right.
* `mosaic`: the first image large on the start side (2/3 of the width), the next two stacked on the end side (1/3, half height each, `gap` between); a “+N” overlay on the last tile when there are more than 3 images; tapping a tile opens the fullscreen viewer at that image (when `zoom`).
* `thumbs` + `thumbsPosition` bottom | end [bottom]: `end` puts the thumbnail strip vertically on the end side.
* `fit` cover | contain [cover] (contain = letterboxed on the theme's surface-alt colour); `gap` 0..24 [8] for thumbs/grid/peek/rail/mosaic; `indicator` only applies to carousel and peek.
* `parallax` (bool [false]): while the page scrolls the gallery content translates down by 50 % of the scroll offset (offset clamped to the gallery's height), the gallery box stays clipped; only on vertical scrolling screens, ignored when the gallery is not at the top.
A product with one image shows just that image (no rail/indicators) in every layout; with no image the usual placeholder.

## 2. `product.variations`
New `variant` values `segmented` (a joined button group: equal-width cells, 1 px outline dividers, the chosen cell filled with the accent; wraps to rows) and `cards` (each option a small card: label + the variation's thumbnail when it has an image + the price, or “+$5” relative to the cheapest when prices differ; the chosen card has a 2 px accent border). Unavailable options follow `outOfStock` as today. New props: `showSelectedLabel` (the attribute heading reads “Color: Black”, the value in bold), `guideLabel` (translatable link text shown at the END of the heading row, underlined) and `guideAction` (action run on tap, typically `modal`/`navigate`; only offered when the label is set).

## 3. `product.price`
New `layout` inline | stacked [inline] (stacked = the sale/current price on the first line, the crossed-out regular price and the savings under it) and `savingsStyle` text | pill [text] (pill = rounded pill, `$sale` background, light text: “-25%” or “Save $15” following `savings`).

## 4. `product.reviews`
New `layout` list | carousel [list]: carousel = horizontal snapping cards (280 px wide, gap 12, surface card): stars, review text (4 lines), author and date. The summary (when `showSummary`) stays on top in both layouts.

## 5. `info.rows` (new, Content; usable on any screen)
Props: `items` (1..8 of `{id, icon, title, subtitle, action}`), `layout` list | grid | chips [list], `columns` 2..4 [2] (grid), `iconStyle` plain | circle | rounded [plain] (circle/rounded = the icon on a container tinted with the icon colour at 14 %), `iconColor` [$primary], `dividers` [true] (list).
list: icon + title (+ subtitle under it) per row, a chevron when the row has an action; grid: cards (surface-alt, radius `md`, padding 12) with the icon on top, title, subtitle; chips: wrapping pills (icon + title only, no subtitle). Rows with an action are tappable (the action runs).

## 6. App bar: scroll effect and round buttons (screen `appBar`)
`appBar.scrollEffect` none | solidify [none] and `appBar.buttonStyle` plain | circle [plain] (schema/types.ts `AppBar`).
* `solidify` applies to `mode: transparent` (the bar overlays the body): at scroll offset 0 the bar is fully transparent with no title; as the offset goes from 0 to 80 px the bar fades to its solid colour (`appBar.background`, else the theme's surface), a 1 px divider fades in and the title fades in; icons switch from the over-image colour (`appBar.foreground`, else white) to the on-surface colour. Other modes ignore it.
* `circle`: the back button and the action icons sit on 40 px round backings (black at 35 % while the bar is transparent/over the image; the backing fades out as the bar solidifies). In solid bars the backings are surface-alt.
* Both need the screen's vertical scroll offset; the app and the designer's Preview provide it (the same source as `gallery.parallax`).

## 7. Validation
All new props are registry-driven. `appBar.scrollEffect` / `appBar.buttonStyle`: enum errors with the existing app-bar issue codes; `solidify` with a mode other than `transparent` is a warning `scroll_effect_ignored` (documented). `info.rows` items need a title or an icon (warning `empty_info_row` otherwise).

## 8. Templates
Screen templates for the `product` system kind (each keeps the screen's required blocks): **Product — marketplace** (`rail` gallery, title, rating, stacked price with pill, segmented options with size guide, info rows list, pinned tabs Description / Specs / Reviews with carousel reviews, related products, sticky bottom bar with price + add to cart), **Product — peek & buy bar** (peek gallery, price pill, swatches with chosen label, info chips, accordion details, reviews list, related; sticky buy bar), **Product — parallax sheet** (transparent solidifying app bar with circle buttons, parallax gallery with a curved bottom edge, option cards, reviews carousel), **Product — editorial mosaic** (mosaic gallery, large title, swatches, size guide, info grid, description, “Complete the look” rail), **Product — compact quick buy** (compact contain gallery, inline price with stock, quantity stepper + add to cart in a sticky bottom bar, short description, info chips),  The existing classic and immersive product templates stay. Sections: **Delivery & returns rows**, **Product details tabs**, **Buy bar**. The `quick-delivery` app's product screen uses the compact quick buy layout.

## 9. Where the feature lives
Addon (Python validator, registry tests), designer (renderers in Edit and Preview, inspector), Flutter engine (blocks, app bar scroll effect), templates. Every registry entry of this feature has validator coverage, designer canvas rendering with inspector editing, an engine builder and tests.

## 10. Designer notes (product)
How the designer canvas draws this (`designer/src/canvas/renderer/product-logic.ts` holds the numbers, `product-gallery.tsx`, `info-rows.tsx`, `appbar-effect.ts`); aligned with the app (docs/ENGINE.md §19):
* **Size guide link**: on the attribute whose name matches `size|مقاس`, else on the LAST attribute (`guideAttributeIndex`; the app looks at the name only, the designer also tests the slug, which in Odoo is an opaque `a<id>` and never matches); one link, not one per heading row.
* **App bar**: `solidify` fades to `appBar.background`, else the theme surface; the end icon colour is always the theme text colour; with `buttonStyle: plain` no scrim is drawn (the over-image icons are the foreground colour, white by default); round backings are 40 px, black 35 % × (1 − t) on a clear bar. Edit mode draws the clear state with a “Scroll in Preview…” hint and a Show solid / Show clear toggle (not saved). A screen opens scrolled to its top.
* **Option cards** (`optionCards`, the app's rules): price = cheapest purchasable variation of the option that agrees with the OTHER explicit choices (in-stock first); picture = the first of those variations' images, else the option's own, shown only when the options do not all share one (the slot is a placeholder for an option without one); the cheapest option shows its price, dearer ones `+delta`, equal prices show the price on every card; sold out = nothing purchasable and in stock leads from it; `hide` keeps the chosen option. Without `variations` (the live detail has only `variationIds`) the cards show the product price and no picture.
* **Gallery**: `rail` and `thumbs` + `end` are the same 64 px rail (all pictures, at most `min(big picture height, 5)` thumbnails tall, scrolls beyond that and follows the selection; selected 2 px accent, others 1 px line); `thumbs` below is a 60 px strip; `mosaic` is `2fr 1fr` (two pictures = big + one full-height tile, “+N” on the third); `peek` pages are 88 % wide with the gap as their own end padding, dots centred under the active page, counter at the start, no zoom button; `grid` shows up to five pictures; an unset `gap` keeps grid 4 / everything else 8.
* **Parallax**: only the MEDIA moves (`0.5 × clamp(offset, 0, height)` down inside a clipping box); the indicator, zoom button and the thumbnail rail/strip stay put; “at the top” = the media's top edge within the body's top padding + 1 px (status bar of an edge-to-edge screen 44 + a transparent bar 56). One scroll listener on the phone body (`ScrollSource`) is shared with the pin controller and the app bar effect.
* **Reviews carousel** bleeds to the screen edge: the first card starts on the content edge, the strip scrolls under the block's (and its parents') padding on both sides. `product.quantity` and `product.rating` keep their own height and sit centred inside a row (bottom bar).
* **Other**: `showSelectedLabel` bolds the chosen value (the muted value was always shown); `savingsStyle: pill` is solid `$sale` with white text, `text` the tinted label (both isolated left-to-right); `scroll_effect_ignored` (screen) and `empty_info_row` (block, `props.items[i]`) are also raised locally and the local screen-level warning hides the server's duplicate.
