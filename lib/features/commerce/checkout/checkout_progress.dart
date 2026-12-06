// checkout.flow `progress` (docs/CART_CHECKOUT_LAYOUTS.md §6, only for `variant: steps`): numbered | dots | bar | none.
// `numbered` = circles 1-2-3 joined by lines, the name of the CURRENT step under its circle, completed steps with a check;
// `dots` = a row of 8 px dots (the current one a 22 px pill); `bar` = one 4 px rounded bar that fills 250 ms per step; `none` draws nothing.
// The older step header (labels beside every circle) stays in checkout_flow.dart for nodes that never set `progress`.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../engine/app_icons.dart';
import '../../../engine/contracts.dart';
import '../common/ui.dart';
import '../strings.dart';

const List<String> kProgressStyles = ['numbered', 'dots', 'bar', 'none'];

/// `progress` value → one of [kProgressStyles]; anything else (and an absent prop is handled by the caller) is `numbered`.
String progressStyleOf(String raw) => kProgressStyles.contains(raw) ? raw : 'numbered';

class CheckoutProgress extends StatelessWidget {
  const CheckoutProgress({super.key, required this.style, required this.titles, required this.current, required this.onTap});
  final String style;
  final List<String> titles;
  final int current;

  /// a completed step was tapped (numbered only)
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    if (style == 'none' || titles.isEmpty) return const SizedBox.shrink();
    final index = current.clamp(0, titles.length - 1);
    final visual = switch (style) {
      'dots' => _Dots(count: titles.length, current: index),
      'bar' => _Bar(count: titles.length, current: index),
      _ => _Numbered(titles: titles, current: index, onTap: onTap),
    };
    return Semantics(
      label: ct(context, 'checkout.step', {'n': index + 1, 'total': titles.length, 'name': titles[index]}),
      excludeSemantics: true,
      child: visual,
    );
  }
}

class _Numbered extends StatelessWidget {
  const _Numbered({required this.titles, required this.current, required this.onTap});
  final List<String> titles;
  final int current;
  final void Function(int index) onTap;

  static const double _circle = 28;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = titles.length;
    Widget circle(int i) {
      final done = i < current;
      final reached = i <= current;
      return InkWell(
        onTap: done ? () => onTap(i) : null,
        customBorder: const CircleBorder(),
        child: Container(
          width: _circle,
          height: _circle,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: reached ? t.primary : t.surfaceAlt),
          child: done
              ? AppIcon(AppIcons.check, size: 16, color: t.onPrimary)
              : Text('${i + 1}', maxLines: 1, style: tabular(textOf(context, 'label', color: reached ? t.onPrimary : t.textMuted, weight: FontWeight.w600))),
        ),
      );
    }

    // circles at the two ends of the row, joined by 2 px lines (a line is primary once the step after it was reached)
    final row = Row(
      children: [
        for (var i = 0; i < n; i++) ...[
          circle(i),
          if (i < n - 1) Expanded(child: Container(height: 2, margin: const EdgeInsetsDirectional.symmetric(horizontal: 4), color: i < current ? t.primary : t.border)),
        ],
      ],
    );
    // the name of the CURRENT step under its circle: the first one at the start edge, the last one at the end edge, the others centred on theirs
    final label = LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        final centre = n == 1 ? width / 2 : _circle / 2 + current * (width - _circle) / (n - 1);
        final first = current == 0, last = current == n - 1 && n > 1;
        final labelWidth = (first || last ? math.min(width * 0.5, 180.0) : math.max(56.0, math.min(2 * math.min(centre, width - centre), width * 0.6))).toDouble();
        final left = first ? 0.0 : (last ? width - labelWidth : (centre - labelWidth / 2).clamp(0.0, math.max(0.0, width - labelWidth)).toDouble());
        final x = width - labelWidth <= 0 ? 0.0 : left / (width - labelWidth) * 2 - 1;
        return Align(
          alignment: AlignmentDirectional(x, 0),
          child: SizedBox(
            width: labelWidth,
            child: Text(titles[current], maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: first ? TextAlign.start : (last ? TextAlign.end : TextAlign.center), style: textOf(context, 'label', weight: FontWeight.w600)),
          ),
        );
      },
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [row, const SizedBox(height: 6), label]);
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});
  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
              margin: const EdgeInsetsDirectional.symmetric(horizontal: 3),
              width: i == current ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(color: i <= current ? t.primary : t.border, borderRadius: BorderRadius.circular(999)),
            ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.count, required this.current});
  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final target = (current + 1) / count;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: target),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: t.surfaceAlt),
              FractionallySizedBox(alignment: AlignmentDirectional.centerStart, widthFactor: v.clamp(0.0, 1.0).toDouble(), child: ColoredBox(color: t.primary)),
            ],
          ),
        ),
      ),
    );
  }
}
