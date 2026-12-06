// Allow-list HTML sanitiser for `richtext` and product descriptions (port of designer/src/canvas/renderer/sanitize.ts,
// the same subset the PHP side keeps with kses). Bound values are DATA: they are HTML-escaped before substitution so
// a review text like `<a href="https://evil.example/">` renders as text, and the result is sanitised after.
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../expr/expr.dart';

const Set<String> _tags = {
  'p', 'br', 'strong', 'b', 'em', 'i', 'u', 's', 'a', 'ul', 'ol', 'li', 'h1', 'h2', 'h3', 'h4', 'blockquote', 'span', 'small', 'sup', 'sub', 'hr', 'code',
};
const Set<String> _void = {'br', 'hr'};

/// Dropped with their content (everything else that is not allowed is unwrapped: its text stays).
const Set<String> _dropped = {
  'script', 'style', 'iframe', 'object', 'embed', 'template', 'svg', 'math', 'img', 'picture', 'video', 'audio', 'source', 'canvas', 'noscript',
  'form', 'input', 'button', 'select', 'textarea', 'link', 'meta', 'base', 'frame', 'frameset', 'head', 'title',
};

final RegExp _safeHref = RegExp(r'^(https?:|mailto:|tel:)', caseSensitive: false);
final RegExp _safeColor = RegExp(r'^(#[0-9a-fA-F]{3,8}|(rgb|rgba|hsl|hsla)\([0-9.,%\s/deg+-]*\)|[a-zA-Z]{3,20})$');
final RegExp _ws = RegExp(r'[\u0000- \u007F]+');

/// `&`, `<`, `>`, `"`, `'` → entities.
String escapeHtml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#39;');

String _escapeText(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// Substitutes `{{bindings}}` in an HTML template with HTML-escaped values (bindings are data, not markup).
String interpolateHtml(String template, Map<String, Object?> scope, [ExprOptions opts = const ExprOptions()]) =>
    interpolateEncoded(template, scope, opts, escapeHtml);

/// `href` allowed when it is http(s), mailto or tel (after removing control characters / whitespace, like browsers).
String? _href(String v) {
  final t = v.replaceAll(_ws, '');
  return _safeHref.hasMatch(t) ? t : null;
}

/// `style` of a span: only `color` survives.
String? _style(String v) {
  for (final decl in v.split(';')) {
    final i = decl.indexOf(':');
    if (i < 0) continue;
    final prop = decl.substring(0, i).trim().toLowerCase();
    final val = decl.substring(i + 1).trim();
    if (prop == 'color' && _safeColor.hasMatch(val)) return 'color: $val';
  }
  return null;
}

void _clean(dom.Node node, StringBuffer out) {
  if (node is dom.Text) {
    out.write(_escapeText(node.data));
    return;
  }
  if (node is! dom.Element) {
    if (node is dom.DocumentFragment) {
      for (final c in node.nodes) {
        _clean(c, out);
      }
    }
    return; // comments, doctypes
  }
  final tag = (node.localName ?? '').toLowerCase();
  if (_dropped.contains(tag)) return;
  if (!_tags.contains(tag)) {
    for (final c in node.nodes) {
      _clean(c, out);
    }
    return;
  }
  out.write('<$tag');
  if (tag == 'a') {
    final href = node.attributes['href'];
    final safe = href == null ? null : _href(href);
    if (safe != null) out.write(' href="${escapeHtml(safe)}"');
    final target = node.attributes['target'];
    if (target == '_blank' || target == '_self') out.write(' target="$target"');
    out.write(' rel="noopener noreferrer"');
  } else if (tag == 'span') {
    final st = node.attributes['style'];
    final safe = st == null ? null : _style(st);
    if (safe != null) out.write(' style="${escapeHtml(safe)}"');
  }
  out.write('>');
  if (_void.contains(tag)) return;
  for (final c in node.nodes) {
    _clean(c, out);
  }
  out.write('</$tag>');
}

/// Keeps only the allow-listed tags/attributes: b, strong, i, em, u, s, a[href|target|rel], br, p, ul, ol, li, h1–h4,
/// span[style=color only], blockquote (+ small, sup, sub, hr, code like the designer). Never throws.
String sanitizeHtml(String html) {
  if (html.isEmpty) return html;
  try {
    final frag = html_parser.parseFragment(html);
    final out = StringBuffer();
    for (final c in frag.nodes) {
      _clean(c, out);
    }
    return out.toString();
  } catch (_) {
    return _escapeText(html.replaceAll(RegExp(r'<[^>]*>'), ''));
  }
}
