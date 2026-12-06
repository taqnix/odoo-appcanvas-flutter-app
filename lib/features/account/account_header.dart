// account.header — avatar + name/email for members; for guests a prompt row that opens sign-in (or two buttons).
// Variants (docs/ACCOUNT_LAYOUTS.md §1): row (the classic look, unchanged), card, hero, centered, compact. The designer's renderer
// (designer/src/canvas/renderer/account.tsx) is the reference for the anatomy.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/account.dart';
import '../../core/providers.dart';
import '../../engine/blocks/kit.dart' show ThemedButton;
import '../../engine/contracts.dart';
import '../../engine/icons.dart';
import '../../engine/render/style_box.dart' show CssLinearGradient, borderRadiusOf;
import 'account_layout_kit.dart';
import 'account_strings.dart';
import 'account_summary.dart';
import '../../engine/app_icons.dart';

const _variants = {'row', 'card', 'hero', 'centered', 'compact'};

String _variantOf(NodeContext n) {
  final v = n.option('variant', fallback: 'row');
  return _variants.contains(v) ? v : 'row';
}

Widget buildAccountHeader(BuildContext context, NodeContext n) {
  final variant = _variantOf(n);
  // hero / card paint their own panel when the node has no background; the node's padding then lives inside it
  if (variant == 'hero' || variant == 'card') {
    final panel = !hasOwnBackground(n);
    return styledWithPanel(
      n,
      context,
      panel: panel,
      fallback: variant == 'hero' ? const EdgeInsetsDirectional.symmetric(vertical: 24, horizontal: 16) : (panel ? const EdgeInsetsDirectional.all(16) : const EdgeInsetsDirectional.symmetric(vertical: 12)),
      builder: (padding) => _AccountHeader(n: n, variant: variant, panel: panel, padding: padding),
    );
  }
  return n.styled(_AccountHeader(n: n, variant: variant, panel: false, padding: EdgeInsetsDirectional.symmetric(vertical: variant == 'compact' ? 8 : 12)));
}

String initialsOf(User u) {
  final parts = [u.firstName, u.lastName].where((s) => s.trim().isNotEmpty).toList();
  final source = parts.isNotEmpty ? parts : u.name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (source.isEmpty) return u.email.isNotEmpty ? u.email.characters.first.toUpperCase() : '?';
  return source.take(2).map((s) => s.characters.first.toUpperCase()).join();
}

/// `greeting` with `{name}` = the first name, else the full name, else the placeholder is removed together with the separator in
/// front of it ("Welcome back, {name}" -> "Welcome back"). Empty when nothing is left.
String resolveGreeting(String greeting, User user) {
  var s = greeting.trim();
  if (s.isEmpty) return '';
  final first = user.firstName.trim().isNotEmpty ? user.firstName.trim() : user.name.trim();
  if (first.isNotEmpty) return s.replaceAll('{name}', first).trim();
  const sep = r'\s,،:;\-–—';
  final leading = RegExp('^\\s*\\{name\\}\\s*[$sep]*\\s*');
  final lead = leading.hasMatch(s);
  s = s.replaceFirst(leading, '').replaceAll(RegExp('\\s*[$sep]?\\s*\\{name\\}'), '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  if (lead && s.isNotEmpty) s = s[0].toUpperCase() + s.substring(1);
  return s;
}

/// Everything the header reads from the node, clamped and defaulted (an unknown value is the default, nothing throws).
class _Config {
  _Config(NodeContext n, BuildContext context)
      : avatarSize = clampedProp(n.value('avatarSize'), 40, 120),
        rounded = n.option('avatarShape') == 'rounded',
        textColor = n.color('textColor'),
        showAvatar = n.flag('showAvatar', fallback: true),
        showEmail = n.flag('showEmail', fallback: true),
        greeting = n.text('greeting'),
        showMemberSince = n.flag('showMemberSince'),
        memberSinceLabel = labelOf(n, context, 'memberSinceLabel', 'memberSince'),
        showEdit = n.flag('showEditButton'),
        editLabel = labelOf(n, context, 'editLabel', 'edit.profile'),
        guestButtons = n.flag('guestButtons'),
        signInLabel = labelOf(n, context, 'signInLabel', 'signIn'),
        registerLabel = labelOf(n, context, 'registerLabel', 'signUp'),
        prompt = n.text('loginPrompt', fallback: 'Sign in for a better experience');

  final double? avatarSize;
  final bool rounded;
  final Color? textColor;
  final bool showAvatar;
  final bool showEmail;
  final String greeting;
  final bool showMemberSince;
  final String memberSinceLabel;
  final bool showEdit;
  final String editLabel;
  final bool guestButtons;
  final String signInLabel;
  final String registerLabel;
  final String prompt;
}

double _defaultAvatar(String variant) => switch (variant) { 'hero' => 88, 'centered' => 96, 'compact' => 40, _ => 56 };

double _gap(String variant) => switch (variant) { 'hero' || 'row' => 16.0, 'compact' || 'centered' => 12.0, _ => 14.0 };

class _AccountHeader extends ConsumerWidget {
  const _AccountHeader({required this.n, required this.variant, required this.panel, required this.padding});
  final NodeContext n;
  final String variant;
  /// the header paints its own surface (hero gradient / card) because the node has no background
  final bool panel;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final auth = ref.watch(authProvider);
    final cfg = _Config(n, context);
    final user = auth.user;
    final member = auth.isLoggedIn && user != null;
    final heroPanel = variant == 'hero' && panel;
    final cardPanel = variant == 'card' && panel;
    final heroDark = Color.lerp(t.primary, Colors.black, 0.3)!;
    // what the text sits on: the node's own background, else the hero's gradient; the card surface and the page take theme text
    final background = heroPanel ? meanColor([t.primary, heroDark]) : (hasOwnBackground(n) ? ownBackgroundColor(n, t) : null);
    final ink = TextInk.of(t, custom: cfg.textColor, background: background);

    DateTime? since;
    if (member && cfg.showMemberSince) since = ref.watch(accountSummaryProvider.select((s) => s.data?.memberSince));

    final radius = borderRadiusOf(nodeStyle(n)['radius'], t);
    final tapRadius = (radius ?? BorderRadiusDirectional.circular(heroPanel || cardPanel ? radiusToken(t, 'lg', 20) : t.cardRadius)).resolve(Directionality.of(context));
    final onPanel = heroPanel || background != null || cfg.textColor != null;
    Widget body = member ? Padding(padding: padding, child: _member(context, ref, t, cfg, user, ink, since, onPanel)) : _guest(context, ref, t, cfg, ink, background, tapRadius, onPanel);
    if (member && cfg.showMemberSince) body = SummaryRefresh(child: body);

    if (heroPanel) {
      // top corners are square unless the node gives per-corner radii; the bottom corners keep the node's radius
      final nodeRadius = nodeStyle(n)['radius'];
      final corners = radius == null ? null : (nodeRadius is Map ? radius : BorderRadiusDirectional.only(bottomStart: radius.bottomStart, bottomEnd: radius.bottomEnd));
      return DecoratedBox(
        decoration: BoxDecoration(gradient: CssLinearGradient(angle: 160, colors: [t.primary, heroDark]), borderRadius: corners),
        child: body,
      );
    }
    if (cardPanel) {
      return DecoratedBox(
        decoration: BoxDecoration(color: t.surface, borderRadius: radius ?? BorderRadiusDirectional.circular(radiusToken(t, 'lg', 20)), boxShadow: nodeStyle(n)['shadow'] == null ? t.shadow('sm') : null),
        child: body,
      );
    }
    return body;
  }

  // ------------------------------------------------------------------------------------------------------------ members
  Widget _member(BuildContext context, WidgetRef ref, TokenSet t, _Config cfg, User user, TextInk ink, DateTime? since, bool onPanel) {
    final name = user.name.isNotEmpty ? user.name : user.email;
    final greeting = resolveGreeting(cfg.greeting, user);
    final hero = variant == 'hero';
    final centered = variant == 'centered';
    final compact = variant == 'compact';
    final sinceText = since == null ? '' : cfg.memberSinceLabel.replaceAll('{date}', monthYear(context, since));
    final align = centered ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    final showEmailLine = cfg.showEmail && user.email.isNotEmpty && user.email != name;
    final nameVariant = hero || centered ? 'headline' : 'title';

    TextStyle soft(String v) => t.text(v).copyWith(color: ink.soft);

    final lines = <Widget>[
      if (greeting.isNotEmpty) Text(greeting, style: soft('bodySmall'), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: textAlign),
      Text(name, style: t.text(nameVariant).copyWith(color: ink.strong), maxLines: hero || centered ? 2 : 1, overflow: TextOverflow.ellipsis, textAlign: textAlign),
      if (showEmailLine) Text(user.email, style: soft(compact ? 'caption' : 'bodySmall'), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: textAlign),
      if (sinceText.isNotEmpty && hero)
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 8),
          child: DecoratedBox(
            decoration: BoxDecoration(color: ink.strong.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 3),
              child: Text(sinceText, style: t.text('caption').copyWith(color: ink.strong), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        )
      else if (sinceText.isNotEmpty)
        Padding(padding: const EdgeInsetsDirectional.only(top: 2), child: Text(sinceText, style: soft('caption'), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: textAlign)),
      if (cfg.showEdit && hero) Padding(padding: const EdgeInsetsDirectional.only(top: 10), child: _EditPill(label: cfg.editLabel, ink: ink, outlined: false, onTap: () => _openProfile(context, ref))),
    ];
    final textBlock = Column(crossAxisAlignment: align, mainAxisSize: MainAxisSize.min, children: lines);
    final avatar = cfg.showAvatar ? _Avatar(size: cfg.avatarSize ?? _defaultAvatar(variant), rounded: cfg.rounded, user: user, ink: ink, ring: hero, onPanel: onPanel) : null;
    final gap = _gap(variant);

    if (centered) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (avatar != null) ...[avatar, SizedBox(height: gap)],
          textBlock,
          if (cfg.showEdit) ...[const SizedBox(height: 10), _EditPill(label: cfg.editLabel, ink: ink, outlined: true, onTap: () => _openProfile(context, ref))],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (avatar != null) ...[avatar, SizedBox(width: gap)],
        Expanded(child: textBlock),
        if (cfg.showEdit && !hero) ...[
          const SizedBox(width: 8),
          _EditIconButton(label: cfg.editLabel, ink: ink, onTap: () => _openProfile(context, ref)),
        ],
      ],
    );
  }

  void _openProfile(BuildContext context, WidgetRef ref) => context.nav.open(systemScreenSlug(ref, 'profile'));

  // ------------------------------------------------------------------------------------------------------------- guests
  Widget _guest(BuildContext context, WidgetRef ref, TokenSet t, _Config cfg, TextInk ink, Color? background, BorderRadius tapRadius, bool onPanel) {
    final hero = variant == 'hero';
    final centered = variant == 'centered';
    final compact = variant == 'compact';
    final align = centered ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    final title = at(context, 'guest.title');
    final gap = _gap(variant);
    void signIn() => context.nav.modal<bool>(systemScreenSlug(ref, 'login'));
    void register() => context.nav.modal<bool>(systemScreenSlug(ref, 'register'));
    // the sign-in / create-account pair sits under the prompt: a light filled + an outlined button on a dark panel, the theme pair elsewhere
    final dark = ink.onDark;
    final base = dark ? ink.strong : t.primary;
    final onBase = dark ? Color.lerp(background ?? t.primary, Colors.black, 0.25) : null;
    final buttons = cfg.guestButtons
        ? Padding(
            padding: const EdgeInsetsDirectional.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: centered ? WrapAlignment.center : WrapAlignment.start,
              children: [
                ThemedButton(key: const ValueKey('account.header.signInButton'), label: cfg.signInLabel, size: 'sm', color: base, foreground: onBase, onPressed: signIn),
                ThemedButton(key: const ValueKey('account.header.registerButton'), label: cfg.registerLabel, size: 'sm', variant: 'outline', color: base, onPressed: register),
              ],
            ),
          )
        : null;
    final texts = Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: t.text(hero || centered ? 'headline' : 'title').copyWith(color: ink.strong), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: textAlign),
        if (cfg.prompt.isNotEmpty) Text(cfg.prompt, style: t.text(compact ? 'caption' : 'bodySmall').copyWith(color: ink.soft), maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: textAlign),
        ?buttons,
      ],
    );
    final avatar = cfg.showAvatar ? _Avatar(size: cfg.avatarSize ?? _defaultAvatar(variant), rounded: cfg.rounded, ink: ink, ring: hero, onPanel: onPanel) : null;
    final chevron = !cfg.guestButtons && !hero && !centered;
    final row = centered
        ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [if (avatar != null) ...[avatar, SizedBox(height: gap)], texts])
        : Row(
            children: [
              if (avatar != null) ...[avatar, SizedBox(width: gap)],
              Expanded(child: texts),
              if (chevron) ...[
                const SizedBox(width: 12),
                AppIcon(AppIcons.chevronRight, color: ink.soft),
              ],
            ],
          );
    final padded = Padding(padding: padding, child: row);
    if (cfg.guestButtons) return padded;

    // the whole header is the sign-in control (no button of its own: screens add their own call to action, and two "Sign in" buttons
    // on one screen were a duplicate)
    return Semantics(
      button: true,
      label: '$title. ${cfg.prompt}. ${at(context, 'signIn')}',
      onTap: signIn,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('account.header.signIn'),
          borderRadius: tapRadius,
          onTap: signIn,
          child: padded,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------------------------------ pieces
class _Avatar extends StatelessWidget {
  const _Avatar({required this.size, required this.rounded, required this.ink, this.user, this.ring = false, this.onPanel = false});
  final double size;
  final bool rounded;
  final TextInk ink;
  /// null = the guest placeholder
  final User? user;
  /// 3 px white ring at 60 % (hero)
  final bool ring;
  /// the avatar sits on a coloured panel (the hero gradient, a node background, a custom text colour): it is drawn in the text colour
  /// of the panel instead of the theme's primary (which can be the panel's own colour)
  final bool onPanel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final u = user;
    final tint = onPanel ? ink.strong.withValues(alpha: 0.2) : (u == null ? t.surfaceAlt : t.primary.withValues(alpha: 0.12));
    final url = u?.avatar;
    final safe = url != null && (url.startsWith('https://') || url.startsWith('http://')) ? url : null;
    final initials = u == null
        ? AppIcon(AppIcons.personOutline, size: size * 0.5, color: onPanel ? ink.strong : t.textMuted)
        : Text(initialsOf(u), style: t.text('title').copyWith(color: onPanel ? ink.strong : t.primary, fontSize: size * 0.34), maxLines: 1);
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey('account.header.avatar'),
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tint,
          shape: rounded ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: rounded ? BorderRadius.circular(size * 0.28) : null,
          border: ring ? Border.all(color: Colors.white.withValues(alpha: 0.6), width: 3) : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            Center(child: initials),
            if (safe != null) CachedNetworkImage(imageUrl: safe, fit: BoxFit.cover, fadeInDuration: const Duration(milliseconds: 150), placeholder: (_, _) => const SizedBox.shrink(), errorWidget: (_, _, _) => const SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}

/// 40 px text-less icon button at the end of a row / card / compact header (a 44 px tap target).
class _EditIconButton extends StatelessWidget {
  const _EditIconButton({required this.label, required this.ink, required this.onTap});
  final String label;
  final TextInk ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('account.header.edit'),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Center(child: Icon(context.designerIcon('edit'), size: 20, color: ink.onDark ? ink.strong : t.textMuted))),
          ),
        ),
      ),
    );
  }
}

/// "Edit profile" pill under the text of a hero (tinted) or centered (outlined in the accent) header.
class _EditPill extends StatelessWidget {
  const _EditPill({required this.label, required this.ink, required this.outlined, required this.onTap});
  final String label;
  final TextInk ink;
  final bool outlined;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = outlined && !ink.onDark ? t.primary : ink.strong;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: outlined ? Colors.transparent : color.withValues(alpha: 0.16),
        shape: StadiumBorder(side: BorderSide(color: outlined ? color : color.withValues(alpha: 0.45), width: outlined ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('account.header.edit'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
              child: Center(widthFactor: 1, child: Text(label, style: t.text('label').copyWith(color: color, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ),
          ),
        ),
      ),
    );
  }
}
