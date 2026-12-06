// Actions (docs/ENGINE.md §7): all registry.actions types. `when` is checked first, every run fires analytics `tap`
// (throttled), failures show a toast and never throw. URLs are re-checked AFTER expression substitution.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/providers.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../data/data_layer.dart' show resolveDeep;
import '../expr/conditions.dart';
import '../expr/expr.dart';
import '../expr/l10n.dart';
import '../release/release_store.dart';
import '../render/diagnostics.dart';
import '../render/engine_scope.dart';
import '../render/safe_url.dart';
import '../runtime/feature_gate.dart';
import '../runtime/prefs.dart';
import '../strings.dart';

/// Opens external URLs (url_launcher in the app, fakes in tests).
typedef UrlOpener = Future<bool> Function(Uri uri, {bool external});

Future<bool> _launch(Uri uri, {bool external = true}) async {
  try {
    return await launchUrl(uri, mode: external ? LaunchMode.externalApplication : LaunchMode.inAppBrowserView);
  } catch (_) {
    return false;
  }
}

final urlOpenerProvider = Provider<UrlOpener>((ref) => _launch);

/// Share sheet (share_plus in the app, fakes in tests).
typedef Sharer = Future<void> Function(String text);

Future<void> _share(String text) async {
  await SharePlus.instance.share(ShareParams(text: text));
}

final sharerProvider = Provider<Sharer>((ref) => _share);

final Map<String, DateTime> _lastTap = {};

class ActionRunner {
  ActionRunner({required this.context, required this.container, required this.scope, this.nodeId});

  factory ActionRunner.of(BuildContext context, {required EngineScope scope, String? nodeId}) =>
      ActionRunner(context: context, container: ProviderScope.containerOf(context, listen: false), scope: scope, nodeId: nodeId);

  final BuildContext context;
  final ProviderContainer container;
  final EngineScope scope;
  final String? nodeId;

  ScreenNavigator get _nav => container.read(screenNavigatorProvider);
  ScreenRuntime? get _runtime => scope.runtime;

  String _s(String key, [Map<String, Object?> args = const {}]) => context.mounted ? tr(context, kEngineStrings, key, args: args) : key;

  void _toast(String message, {String tone = 'neutral'}) {
    if (context.mounted) showToast(context, message, tone: tone);
  }

  /// Runs [action]; [extra] adds scope variables (e.g. a repeater item). Never throws.
  Future<void> run(JsonMap? action, {JsonMap extra = const {}}) async {
    if (action == null) return;
    final vars = extra.isEmpty ? scope.vars : {...scope.vars, ...extra};
    await _run(action, vars, depth: 0);
  }

  /// Runs one action; false when it failed (the error toast was shown) so a `sequence` stops there.
  Future<bool> _run(JsonMap a, Map<String, Object?> vars, {required int depth}) async {
    final type = str(a['type']);
    if (type.isEmpty || depth > 8) return true;
    if (a['when'] != null && !evaluateCondition(a['when'], vars)) return true;
    // a feature the release switched off (wishlist, coupons, sharing) does nothing — the controls that lead here are hidden
    if (actionBlocked(a, container.read(appFeaturesProvider), container.read(currentReleaseProvider))) return true;
    if (depth == 0) _trackTap(type);
    Object? p(String k) {
      final v = a[k];
      return resolveBinding(isL10nMap(v) ? resolveL10n(v, scope.lang, scope.defaultLang) : v, vars, scope.options);
    }

    String s(String k) {
      final v = p(k);
      return v is String ? v : toText(v);
    }

    int? id(String k) => intOrNull(p(k) is String ? (p(k) as String).trim() : p(k));

    try {
      switch (type) {
        case 'navigate':
          _nav.open(s('screen'), params: _params(resolveDeep(a['params'], vars, scope.options)));
        case 'modal':
          await _nav.modal<Object?>(s('screen'), params: _params(resolveDeep(a['params'], vars, scope.options)));
        case 'back':
          _nav.back();
        case 'closeModal':
          if (_runtime?.modal == true && context.mounted) Navigator.of(context).maybePop();
        case 'openProduct':
          final i = id('id');
          if (i != null) _nav.openProduct(i);
        case 'openCategory':
          final i = id('id');
          if (i != null) _nav.openCategory(i);
        case 'openCart':
          _nav.openCart();
        case 'search':
          final q = s('query');
          _nav.openSearch(q.isEmpty ? null : q);
        case 'openUrl':
          final uri = safeLinkUri(s('url'));
          if (uri == null) {
            reportEngineIssue('engine_blocked_url', s('url'), context: context.mounted ? context : null);
            return true;
          }
          await _nav.openUrl(uri.toString(), inApp: str(a['mode'], 'inapp') == 'inapp');
        case 'addToCart':
        case 'buyNow':
          final pid = id('productId');
          if (pid == null) return true;
          final qty = (id('quantity') ?? 1).clamp(1, 9999);
          await container.read(cartProvider.notifier).add(productId: pid, variationId: id('variationId') ?? 0, quantity: qty);
          unawaited(HapticFeedback.lightImpact());
          if (type == 'buyNow') {
            final rel = container.read(currentReleaseProvider);
            _nav.open(rel?.slugOfKind('checkout') ?? 'checkout');
          } else if (boolOf(p('openCart'))) {
            _nav.openCart();
          } else {
            _toast(_s('added'), tone: 'success');
          }
        case 'applyCoupon':
          final code = s('code').trim();
          if (code.isEmpty) return true;
          await container.read(cartProvider.notifier).applyCoupon(code);
          _toast(_s('couponApplied', {'code': code}), tone: 'success');
        case 'toggleWishlist':
          final pid = id('productId');
          if (pid == null) return true;
          final on = await container.read(wishlistProvider.notifier).toggle(pid);
          _toast(_s(on ? 'wishAdded' : 'wishRemoved'), tone: on ? 'success' : 'neutral');
        case 'copy':
          await Clipboard.setData(ClipboardData(text: s('text')));
          final msg = s('toast');
          _toast(msg.isEmpty ? _s('copied') : msg, tone: 'success');
        case 'share':
          final text = s('text');
          final rawUrl = s('url');
          final url = rawUrl.isEmpty ? null : safeLinkUri(rawUrl);
          if (rawUrl.isNotEmpty && url == null) return true;
          final body = [text, ?url?.toString()].where((e) => e.isNotEmpty).join('\n');
          if (body.isEmpty) return true;
          await container.read(sharerProvider)(body);
          _track('share', {'url': ?url?.toString()});
        case 'call':
          final phone = s('phone').replaceAll(RegExp(r'[^0-9+*#]'), '');
          if (phone.isNotEmpty) await container.read(urlOpenerProvider)(Uri(scheme: 'tel', path: phone), external: true);
        case 'whatsapp':
          final phone = s('phone').replaceAll(RegExp(r'[^0-9]'), '');
          final text = s('text');
          final uri = Uri.https('wa.me', '/$phone', {if (text.isNotEmpty) 'text': text});
          await container.read(urlOpenerProvider)(uri, external: true);
        case 'email':
          final to = s('to').trim();
          if (to.isEmpty) return true;
          final subject = s('subject');
          await container.read(urlOpenerProvider)(Uri(scheme: 'mailto', path: to, query: subject.isEmpty ? null : 'subject=${Uri.encodeComponent(subject)}'), external: true);
        case 'toast':
          _toast(s('text'), tone: str(a['tone'], 'neutral'));
        case 'setVar':
          final name = s('name');
          final rt = _runtime;
          if (name.isEmpty || rt == null) return true;
          rt.vars.value = {...rt.vars.value, name: p('value')};
        case 'scrollTo':
          final target = _runtime?.contextOf(s('nodeId'));
          if (target != null && target.mounted) await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
        case 'requireAuth':
          final then = a['then'] is Map ? asMap(a['then']) : null;
          if (!_loggedIn()) {
            final rel = container.read(currentReleaseProvider);
            await _nav.modal<Object?>(rel?.slugOfKind('login') ?? 'login');
            if (!_loggedIn()) return true;
          }
          if (then != null) return await _run(then, vars, depth: depth + 1);
        case 'changeLanguage':
          final code = s('code');
          final rel = container.read(currentReleaseProvider);
          if (code.isEmpty || (rel != null && rel.languages.isNotEmpty && !rel.languages.any((l) => l.code == code))) return true;
          container.read(languageProvider.notifier).state = code;
          await container.read(enginePrefsProvider).set(kPrefLanguage, code);
        case 'setTheme':
          final mode = str(a['mode'], 'system');
          if (!const {'light', 'dark', 'system'}.contains(mode)) return true;
          container.read(themeModeProvider.notifier).state = mode;
          await container.read(enginePrefsProvider).set(kPrefTheme, mode);
        case 'logout':
          await container.read(authProvider.notifier).logout();
          _toast(_s('signedOut'));
        case 'refresh':
          await _runtime?.refresh?.call();
        case 'haptic':
          switch (str(a['style'], 'light')) {
            case 'medium':
              await HapticFeedback.mediumImpact();
            case 'heavy':
              await HapticFeedback.heavyImpact();
            case 'success':
              await HapticFeedback.mediumImpact();
            default:
              await HapticFeedback.lightImpact();
          }
        case 'track':
          final event = s('event');
          if (event.isNotEmpty) _track('custom', {'event': event, 'value': ?(a['value'] == null ? null : s('value'))});
        case 'sequence':
          // a failing step stops the sequence (its error toast stays) unless the step sets `continueOnError`
          for (final step in asMapList(a['steps'])) {
            final ok = await _run(step, vars, depth: depth + 1);
            if (!ok && !boolOf(step['continueOnError'])) return false;
          }
        default:
          reportEngineIssue('engine_unknown_action', type, context: context.mounted ? context : null);
      }
    } catch (e) {
      _toast(e is ApiException && e.message.isNotEmpty ? e.message : _s('failed'), tone: 'error');
      return false;
    }
    return true;
  }

  bool _loggedIn() {
    try {
      return container.read(authProvider).isLoggedIn;
    } catch (_) {
      return false;
    }
  }

  Map<String, Object?> _params(Object? v) => v is Map ? {for (final e in v.entries) '${e.key}': e.value} : const {};

  void _trackTap(String type) {
    final key = '${_runtime?.slug}|$nodeId|$type';
    final now = DateTime.now();
    final last = _lastTap[key];
    if (last != null && now.difference(last).inMilliseconds < 800) return;
    _lastTap[key] = now;
    if (_lastTap.length > 200) _lastTap.clear();
    _track('tap', {'action': type}, goal: 'tap');
  }

  /// Analytics event; inside an A/B variant whose goal is [goal] the event carries {exp_key, exp_variant}.
  void _track(String name, JsonMap props, {String? goal}) {
    try {
      final exp = scope.experiment;
      final tagged = exp != null && (goal == null || str(exp['goal'], 'tap') == goal);
      container.read(analyticsProvider).track(
            name,
            screen: _runtime?.slug,
            node: nodeId,
            props: {...props, if (tagged) 'exp_key': exp['key'], if (tagged) 'exp_variant': exp['variant']},
            experiment: tagged ? {'key': exp['key'], 'variant': exp['variant']} : null,
          );
    } catch (_) {
      // analytics is best effort
    }
  }
}
