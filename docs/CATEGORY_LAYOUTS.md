# Category page layouts

Today the registry has `category.list` (circles / cards / chips / grid / list over ONE data source) and `category.tile`. Two layouts that shoppers
know from large apps are missing; this adds them as registry-driven blocks (designer inspector, Python validator and Flutter engine all read
`schema/registry.src.mjs`), plus ready-made screen/section templates.

* **Grouped grid** (`category.groups`): one section per top-level category: a heading, then a grid (3-5 columns) of its sub-categories as tinted
  rounded tiles (image + a 1-3 line label below). The quick-delivery / grocery look.
* **Two-pane browser** (`category.panes`): a rail of top-level categories on the left (selected one with an accent bar, bold), and on the right the
  selected category's sub-categories as round (or rounded) tiles under a heading, optionally with a banner above. The marketplace look.

Both are data-driven (the shop's public product categories, `product.public.category`), tap a tile to open that category, work in RTL, dark mode and text scale 1.5, and fall back
gracefully when a category has no image (see §3). Designs without these blocks are unaffected.

## 1. `category.groups` (Marketing group "Commerce")
Props (all optional; defaults in brackets):
* `source` (datasource `terms`): the categories that become sections. Default query: top-level categories (`parent: 0`), `hideEmpty: true`, ordered by the store's category order.
* `childLimit` (number 0..40, [0] = all): maximum tiles per section; `hideEmptyGroups` (bool [true]): drop sections without children.
* `columns` (number 3..5 [4]), `gap` (number [12]), `rowGap` (number [12]).
* `tileShape` (enum rounded | circle | square [rounded]), `tileBackground` (color [theme surface-alt tint]), `tileRadius` (number 0..48 [16], used by rounded), `imageFit` (enum contain | cover [contain]: product-style photos keep a margin), `imagePadding` (number 0..24 [8]).
* `labelLines` (number 1..3 [2]), `labelAlign` (enum center | start [center]).
* `sectionTitle` (enum headline | title | subtitle [headline]), `showViewAll` (bool [false]: "See all" on the heading opens the section's category), `viewAllLabel` (translatable [“See all”]).
* `includeParentTile` (bool [false]): a first tile “All <parent name>” per section that opens the parent category.
* `placeholder` (enum initial | icon [initial]): what a tile without image shows.
* Slot `item` (optional, `category` scope = the tile's category): a custom tile template replacing the built-in tile (same contract as `category.list`'s slot).
* `provides`: scope `item` of kind `category` inside the slot. Tapping a tile (built-in or custom without its own action) runs `openCategory`.
Data: ONE request per block. The `terms` data source gets two additive query keys, `withChildren` (bool) and `childLimit` (int 0..40): each returned term then carries `children: [{id,name,slug,image,count}]` (first level only, ordered like the store, `hideEmpty` honoured, no recursion). Existing term lists are unchanged.

## 2. `category.panes` (Marketing group "Commerce")
Props:
* `source` (datasource `terms`): the rail entries. Default: top-level categories, `withChildren: true` is forced by the block (the designer/app add the key when building the request).
* Rail: `railWidth` (number 72..140 [96]), `railStyle` (enum bar | pill | fill [bar]: selected row = accent bar on the start edge + bold text / a pill background / a filled row), `railBackground` (color [surface-alt]), `selectedBackground` (color [page background]), `accent` (color [$primary]), `railLabelLines` (1..3 [3]).
* Pane: `columns` (number 2..4 [3]), `tileShape` (enum circle | rounded | square [circle]), `tileBackground` (color [surface-alt]), `imageFit` (contain | cover [cover]), `labelLines` (1..3 [2]), `gap` (number [12]).
* Heading: `headingFrom` (enum category | fixed [category]), `headingText` (translatable; used when fixed, e.g. “Recommendations”), `showAllTile` (bool [true]): first tile “All <category>” (image = the category's own image) opens the category.
* `extraEntries` (list ≤ 4 of `{id, label (translatable), icon, action}`) and `extraPosition` (enum start | end [start]): rail rows that are NOT categories (e.g. “Deals”, “Featured”): tapping one runs its action (it never selects a pane).
* `initial` (enum first | none [first]): first category selected on open; `none` shows only the `top` slot until a rail row is tapped.
* Slot `top` (optional, no scope): nodes shown above the heading in the right pane (a banner, a promo strip…); same for every selected category.
Behaviour: tapping a rail row selects it (instant, 160 ms cross-fade of the pane; the rail row scrolls into view; selection kept while the screen stays open; remembered across rebuilds); the rail and the pane scroll independently. Layout: the block fills the height the screen gives it: on a screen with `scroll: none` it takes the whole body; inside a scrolling screen it gets a fixed height of `max(520, 70 % of the viewport)` unless the node's own `style.height` is set. Selected category without children: the pane shows only the `showAllTile` tile (or an empty-state line “Nothing here yet” if `showAllTile` is off).
Data: the same `terms` request with `withChildren` (no extra requests per selection).

## 3. Tile rendering rules (both blocks, designer and app identical)
Tile = the image area (shape per `tileShape`, background `tileBackground`, `imagePadding`, `imageFit`) with the label under it (`labelLines`, ellipsis, `labelAlign`). A category without image draws the placeholder inside the same tile: `initial` = the first letter of the name (typography `title`, theme text colour at 70 %), `icon` = the Material/Fluent `category` icon at 40 % of the tile width. Square tile aspect ratio 1:1 (image area), label below; circle tiles are circular crops. Counts are not shown. Tap target = whole tile (image + label). In the designer canvas tiles are drawn from the live catalog (or the mock catalog in dev) with the same placeholder rules.

## 4. Validation
`terms` query: `withChildren` boolean, `childLimit` integer 0..40 (warning + clamp outside). All new props are registry-driven (types, ranges, enums); `extraEntries[].action` through the action validator; `category.panes` should have at most 1 per screen (warning `multiple_category_panes`, documented) because each owns a vertical scroll area; both blocks accept only `terms` data sources (the usual `invalid_datasource` error otherwise).

## 5. Templates
Screen templates: **Categories — grouped grid** (themed header with location + search, then `category.groups`), **Categories — two-pane** (app bar "Categories", `category.panes` with a banner in the `top` slot, `extraEntries` Deals/Featured), **Categories — grouped grid with banner**. Sections: **Category groups**, **Category panes**. The `quick-delivery` app's Categories tab uses the grouped grid; the other apps keep their category screens.

## 6. Where the feature lives
Addon (registry entries, validator, `terms` data source), designer (renderers, inspector, canvas data), Flutter engine, templates. Every registry entry of this feature has validator coverage, designer canvas rendering with inspector editing, an engine builder and tests.

## 7. Designer notes (categories)
The designer canvas now draws both blocks exactly like the app (docs/ENGINE.md §17, `app/lib/engine/blocks/category_layouts.dart`); the code is `designer/src/canvas/renderer/categories.tsx` with the pure rules in `categories-logic.ts`. Nothing here differs from the engine any more:
* **Request**: ONE `terms` request per block: the block's own source (default query `{product_cat, parent 0, hideEmpty}` when it has none) + `withChildren: true` + `childLimit`. `childLimit` = the `category.groups` prop when > 0, else the query's own value (panes: only the query's), clamped 0..40; 0 / absent = the key is omitted. A source of another kind: no request, the block draws nothing (edit mode shows a hint). Page size = the query `limit`, else 20. The inspector's data form hides `withChildren` for both blocks and `childLimit` for the grouped grid.
* **Tile**: image area 1:1, filled with `tileBackground` else the theme's `surface-alt` (no tint); the shape clips the whole tile, the image sits `imagePadding` inside it (panes: 0 for cover, 8 for contain); label = `label` style at weight 500, `labelLines`, ellipsis. Placeholder: first character of the name, upper-cased (`title`, text colour at 70 %), or the `category` icon at 40 % of the tile width in the muted text colour. The "All <name>" tile (`All {name}` / `كل {name}` for an Arabic canvas) uses the category's own image and letter. Preview press = 60 % opacity.
* **Groups**: sections 24 apart, heading to grid 12; heading = the name (2 lines max) in the `sectionTitle` style, "See all" at the end (44 px tall, primary, chevron, at most 40 % wide; label = `viewAllLabel` when set, else the localized text); `childLimit` trims the sub-categories only (the All tile is extra); a section with only the parent tile counts as empty (hidden by `hideEmptyGroups`, else heading + "Nothing here yet"); the custom `item` slot applies to every tile including the parent tile (`item.name` = "All <name>").
* **Panes**: rail rows are at least 56 px, centred, `railLabelLines`, unselected = muted text weight 500, selected = weight 700. `bar` = page-coloured row (screen background, else body background, else theme background; or `selectedBackground`) + a 4 px `accent` bar on the start edge, full row height, end corners rounded; `pill` = row inset 6 px, radius 22, filled with the accent at 14 % and accent text (an explicit `selectedBackground` replaces the fill, text colour); `fill` = full-width solid accent with an on-accent text (an explicit `selectedBackground` replaces the fill). Extra rows: icon (22) above the label, muted, never selected, entries with neither label nor icon skipped. The pane has no padding of its own: the `top` slot is full pane width (the nodes' own margin applies), then a block padded 12 / 12 / 12 / 24 with the heading (2 lines, fixed text falls back to "Recommendations"), tiles, or "Nothing here yet".
* **Selection / height**: remembered per block while the canvas re-mounts it; a vanished category falls back to the initial rule; the selected rail row is revealed inside the rail only (nothing when fully visible, else centred, animated after the first time); the pane cross-fades in 160 ms. Height: the node's own `style.height` / `flex` / `aspectRatio` wins; a `scroll: none` screen: the body below the block's top edge; a scrolling screen: `max(520, 70 % of the frame height)` (591 phone, 826 tablet).
* **Editing**: the `top` slot is a drop zone (dashed hint when empty) and a Layers row like every slot; the grouped grid's optional `item` slot shows a drop zone below the sections while the block is selected; a second `category.panes` on a screen gets an inspector note, a palette tooltip and a Health warning `multiple_category_panes` (2nd and later blocks). Clicking a rail row in edit mode selects the block and switches the pane; extra rows run their action in preview only.
* **Mock catalog** (dev designer, `?mock=1`): 8 categories with 3-8 sub-categories each, some without image, one with 0 products (hidden by `hideEmpty`), long names, and "Kids" without any; `terms` honours `withChildren`, `childLimit` and `parent`.
