// Icon names -> Flutter icons (docs/ICONS.md): two sets share one vocabulary.
//
//   Material (default)  schema/icons.json       454 curated names      lib/engine/icons.g.dart        (tool/build_icons.dart)
//   Fluent              schema/icons.fluent.json 2,715 icons            lib/engine/icons.fluent.g.dart (tool/build_fluent_icons.dart)
//                       `fluent_<name>` = regular, `fluent_<name>_filled` = filled
//
// Resolution ([iconOf]):
//  1. `fluent_*` always draws that Fluent glyph, whatever the release's icon style.
//  2. any other name is a Material name; with `iconSet == 'fluent'` (release `theme.iconSet`) it draws its Fluent equivalent from
//     schema/icon-map.json ([kMaterialToFluent]); a name without a map entry draws as Material.
//  3. unknown names draw a help icon of the ACTIVE set (Material `help_outline` / Fluent `question_circle`).
//  4. null / empty -> null.
//  5. RTL needs no code here: the package flags its direction-dependent glyphs (chevron_left/right, arrow_left/right, …) with
//     `matchTextDirection`, so Flutter's `Icon` mirrors them in right-to-left layouts exactly like Material's arrow_back/chevron_right.
//     (Do NOT swap left/right glyphs on top of that: the two flips cancel out.)
// `_outlined/_rounded/_sharp` suffixes of Material names are ignored (as in the designer).
// The active set comes from the theme ([iconSetOf]); the app's own screens use [AppIcons] (lib/engine/app_icons.dart).
import 'package:flutter/material.dart';

import 'icons.fluent.g.dart';
import 'icons.g.dart';

/// `theme.iconSet` values.
const String kIconSetMaterial = 'material';
const String kIconSetFluent = 'fluent';

/// Name prefix of every Fluent icon.
const String kFluentPrefix = 'fluent_';

/// Fluent glyph drawn for unknown names when the Fluent set is active.
const String kFluentHelpIcon = 'fluent_question_circle';

/// `theme.iconSet` -> `material` | `fluent` (absent, wrong type or unknown value -> `material`).
String normalizeIconSet(Object? v) => v == kIconSetFluent ? kIconSetFluent : kIconSetMaterial;

final RegExp _styleSuffix = RegExp(r'_(outlined|rounded|sharp)$');

/// The Fluent equivalent of a Material curated [name] per [map] (exact name first, then without a style suffix).
IconData? fluentOfMaterial(String name, {Map<String, String> map = kMaterialToFluent}) {
  final target = map[name] ?? map[name.replaceFirst(_styleSuffix, '')];
  return target == null ? null : kFluentIconMap[target];
}

/// Designer icon name -> Flutter icon. See the file header for the rules; null/empty -> null.
/// [materialToFluent] is a test seam (defaults to the generated icon-map).
IconData? iconOf(Object? name, {String iconSet = kIconSetMaterial, Map<String, String> materialToFluent = kMaterialToFluent}) {
  if (name is! String || name.trim().isEmpty) return null;
  final n = name.trim();
  final fluentSet = iconSet == kIconSetFluent;
  final help = fluentSet ? kFluentIconMap[kFluentHelpIcon] ?? Icons.help_outline : Icons.help_outline;
  if (n.startsWith(kFluentPrefix)) return kFluentIconMap[n] ?? help;
  if (fluentSet) {
    final f = fluentOfMaterial(n, map: materialToFluent);
    if (f != null) return f;
  }
  return kIconMap[n] ?? kIconMap[n.replaceFirst(_styleSuffix, '')] ?? help;
}

/// Selected-state glyph of a tab or drawer item that has no explicit "icon when selected": a Fluent icon draws its filled twin
/// (Fluent's own convention for the active tab) when it has one. Material names, and Fluent icons without a filled glyph, draw
/// exactly as [iconOf] does. Explicit `fluent_*` names count as Fluent whatever the release's icon style.
IconData? iconOfSelected(Object? name, {String iconSet = kIconSetMaterial, Map<String, String> materialToFluent = kMaterialToFluent}) {
  final base = iconOf(name, iconSet: iconSet, materialToFluent: materialToFluent);
  if (name is! String) return base;
  final n = name.trim();
  final String? target;
  if (n.startsWith(kFluentPrefix)) {
    target = n;
  } else if (iconSet == kIconSetFluent) {
    target = materialToFluent[n] ?? materialToFluent[n.replaceFirst(_styleSuffix, '')];
  } else {
    target = null;
  }
  if (target == null || target.endsWith('_filled')) return base;
  return kFluentIconMap['${target}_filled'] ?? base;
}

/// Icon set of the theme (see `buildThemeData`): the release's `theme.iconSet`.
class IconSetExtension extends ThemeExtension<IconSetExtension> {
  const IconSetExtension(this.set);
  final String set;
  @override
  IconSetExtension copyWith({String? set}) => IconSetExtension(set ?? this.set);
  @override
  IconSetExtension lerp(ThemeExtension<IconSetExtension>? other, double t) => t < 0.5 ? this : (other as IconSetExtension? ?? this);
}

/// Active icon set under the nearest theme (`material` when the theme carries none). Rebuilds the caller when the theme changes.
String iconSetOf(BuildContext context) => Theme.of(context).extension<IconSetExtension>()?.set ?? kIconSetMaterial;

extension IconsContext on BuildContext {
  /// A name from the release (nav tabs, app bar actions, `icon` props…) resolved with the active icon set.
  IconData? designerIcon(Object? name) => iconOf(name, iconSet: iconSetOf(this));

  /// Same, for the selected state of a tab / drawer item without an explicit active icon (see [iconOfSelected]).
  IconData? designerIconSelected(Object? name) => iconOfSelected(name, iconSet: iconSetOf(this));
}
