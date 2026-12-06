import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/catalog.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../core/repositories.dart';
import '../../../engine/blocks/layout.dart' show SnapPhysics;
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../widgets/kit.dart';
import '../widgets/product_scope.dart';
import '../../../engine/app_icons.dart';

Widget buildProductReviews(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final enabled = n.scope('store.reviews') != false;
  return n.styled(ProductDetailScope(
    n: n,
    skeletonHeight: 120,
    builder: (context, d) => ReviewsView(
      product: d,
      lang: n.lang,
      limit: n.number('limit', fallback: 3).toInt().clamp(1, 20),
      carousel: n.option('layout', fallback: 'list') == 'carousel',
      showSummary: n.flag('showSummary', fallback: true),
      allowWrite: enabled && n.flag('allowWrite', fallback: true),
    ),
  ));
}

class ReviewsView extends ConsumerStatefulWidget {
  const ReviewsView({super.key, required this.product, this.lang = 'en', this.limit = 3, this.carousel = false, this.showSummary = true, this.allowWrite = true});
  final ProductDetail product;
  final String lang;
  final int limit;
  /// `layout: carousel`: the reviews are snapping cards in one horizontal row (the summary stays on top)
  final bool carousel;
  final bool showSummary;
  final bool allowWrite;
  @override
  ConsumerState<ReviewsView> createState() => _ReviewsViewState();
}

class _ReviewsViewState extends ConsumerState<ReviewsView> {
  final List<Review> _items = [];
  late ReviewSummary _summary = widget.product.reviews;
  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = reset ? 1 : _page + 1;
      final res = await ref.read(catalogRepositoryProvider).reviews(widget.product.id, page: next, perPage: widget.limit);
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        final ids = _items.map((r) => r.id).toSet();
        _items.addAll(res.items.where((r) => !ids.contains(r.id)));
        _page = res.page;
        _totalPages = res.totalPages;
        if (res.extra['summary'] is Map) _summary = ReviewSummary.fromJson(res.extra['summary']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _write() async {
    final wasLoggedIn = ref.read(authProvider).isLoggedIn;
    final ok = await ensureLoggedIn(context, ref);
    if (!ok || !mounted) return;
    if (!wasLoggedIn) {
      await _load(reset: true);
      if (!mounted) return;
    }
    if (!_summary.canReview) {
      showToast(context, ct(context, 'reviewNotAllowed'), tone: 'error');
      return;
    }
    final result = await showModalBottomSheet<ReviewSubmitResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadiusDirectional.vertical(top: Radius.circular(20))),
      builder: (_) => ReviewForm(productId: widget.product.id),
    );
    if (result == null || !mounted) return;
    if (result.pending) {
      showToast(context, ct(context, 'reviewPending'), tone: 'success');
    } else {
      setState(() => _items.insert(0, result.review));
      showToast(context, ct(context, 'reviewThanks'), tone: 'success');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = _summary;
    final avg = s.count > 0 ? s.average : widget.product.ratingAverage;
    final count = s.count > 0 ? s.count : widget.product.ratingCount;
    final children = <Widget>[BlockHeading(ct(context, 'reviews'), variant: 'title')];
    if (widget.showSummary && count > 0) children.add(_Summary(average: avg, count: count, distribution: s.distribution));
    if (_items.isEmpty && _loading) {
      children.add(Pulse(child: Column(children: [for (var i = 0; i < 2; i++) const Padding(padding: EdgeInsetsDirectional.only(bottom: 8), child: SkeletonBox(height: 72, radius: 12))])));
    } else if (_items.isEmpty && _error != null) {
      children.add(ErrorRow(message: errorText(context, _error!), onRetry: () => _load(reset: true)));
    } else if (_items.isEmpty) {
      children.add(Text(ct(context, 'noReviews'), style: t.text('bodySmall').copyWith(color: t.textMuted)));
    } else {
      if (widget.carousel) {
        children.add(ReviewCarousel(items: _items, lang: widget.lang));
      } else {
        for (final r in _items) {
          children.add(ReviewCard(review: r, lang: widget.lang));
        }
      }
      if (_error != null) {
        children.add(ErrorRow(message: errorText(context, _error!), onRetry: _load));
      } else if (_page < _totalPages) {
        children.add(Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _loading ? null : _load,
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary),
            child: _loading ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.primary)) : Text(ct(context, 'showMoreReviews')),
          ),
        ));
      }
    }
    if (widget.allowWrite) {
      children.add(Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: _write,
          icon: const AppIcon(AppIcons.rateReviewOutlined, size: 18),
          label: Text(ct(context, 'writeReview')),
          style: OutlinedButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.textColor, side: BorderSide(color: t.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
        ),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
    ]);
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.average, required this.count, required this.distribution});
  final double average;
  final int count;
  final Map<int, int> distribution;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final total = distribution.values.fold<int>(0, (a, b) => a + b);
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Semantics(
        label: cn(context, 'ratingLabel', count, args: {'avg': formatRating(average)}),
        excludeSemantics: true,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(formatRating(average), style: t.text('displayMedium').copyWith(color: t.textColor)),
          StarRow(value: average, size: 14),
          const SizedBox(height: 2),
          Text(cn(context, 'reviewsCount', count), style: t.text('caption').copyWith(color: t.textMuted)),
        ]),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final star in const [5, 4, 3, 2, 1])
            Semantics(
              label: '${cn(context, 'starN', star)}: ${distribution[star] ?? 0}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(width: 12, child: Text('$star', style: t.text('caption').copyWith(color: t.textMuted))),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: total == 0 ? 0 : (distribution[star] ?? 0) / total, minHeight: 6, backgroundColor: t.surfaceAlt, color: t.rating),
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

class ReviewCard extends StatelessWidget {
  const ReviewCard({super.key, required this.review, this.lang = 'en'});
  final Review review;
  final String lang;

  String _date(DateTime d) {
    try {
      return DateFormat.yMMMd(lang).format(d);
    } catch (_) {
      return DateFormat.yMMMd().format(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = review;
    final avatar = isSafeUrl(r.avatar, webOnly: true) ? Img(url: r.avatar!) : null;
    return DecoratedBox(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.cardRadius)),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            SizedBox(width: 32, height: 32, child: ClipOval(child: CatalogImage(img: avatar, iconSize: 16))),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(child: Text(r.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor))),
                  if (r.verified) ...[const SizedBox(width: 4), AppIcon(AppIcons.verifiedRounded, size: 14, color: t.success, semanticLabel: ct(context, 'verified'))],
                ]),
                Semantics(label: ct(context, 'ratingShort', args: {'avg': r.rating}), excludeSemantics: true, child: StarRow(value: r.rating.toDouble(), size: 12)),
              ]),
            ),
            if (r.date != null) Text(_date(r.date!), style: t.text('caption').copyWith(color: t.textMuted)),
          ]),
          if (r.content.isNotEmpty) ...[const SizedBox(height: 6), Text(r.content, style: t.text('bodySmall').copyWith(color: t.textColor))],
          if (r.photos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final ph in r.photos.take(3)) SizedBox(width: 64, child: CatalogImage(img: ph, aspect: 1, radius: 8, iconSize: 16))]),
          ],
        ]),
      ),
    );
  }
}

/// Width of a card of the review carousel and the space between two.
const double kReviewCardWidth = 280;
const double kReviewCardGap = 12;

/// `layout: carousel`: the review cards in one horizontal, snapping row (all as tall as the tallest).
class ReviewCarousel extends StatelessWidget {
  const ReviewCarousel({super.key, required this.items, this.lang = 'en'});
  final List<Review> items;
  final String lang;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: const ValueKey('reviews.carousel'),
        scrollDirection: Axis.horizontal,
        // the cards bleed into the padding of the block's box on both sides (the screen's edge clips them), like a peeking pager
        clipBehavior: Clip.none,
        physics: const SnapPhysics(extent: kReviewCardWidth + kReviewCardGap),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: kReviewCardGap, children: [
            for (final r in items) SizedBox(width: kReviewCardWidth, child: ReviewCarouselCard(review: r, lang: lang)),
          ]),
        ),
      );
}

/// One card of the carousel: stars, the text (4 lines), then the author and the date.
class ReviewCarouselCard extends StatelessWidget {
  const ReviewCarouselCard({super.key, required this.review, this.lang = 'en'});
  final Review review;
  final String lang;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final r = review;
    String date(DateTime d) {
      try {
        return DateFormat.yMMMd(lang).format(d);
      } catch (_) {
        return DateFormat.yMMMd().format(d);
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.cardRadius)),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Semantics(label: ct(context, 'ratingShort', args: {'avg': r.rating}), excludeSemantics: true, child: StarRow(value: r.rating.toDouble(), size: 16)),
            if (r.content.isNotEmpty) ...[const SizedBox(height: 8), Text(r.content, maxLines: 4, overflow: TextOverflow.ellipsis, style: t.text('bodySmall').copyWith(color: t.textColor))],
          ]),
          const SizedBox(height: 12),
          // the author at the start, the date at the end; both give way (ellipsis) before the row can overflow
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(r.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor))),
                if (r.verified) ...[const SizedBox(width: 4), AppIcon(AppIcons.verifiedRounded, size: 14, color: t.success, semanticLabel: ct(context, 'verified'))],
              ]),
            ),
            if (r.date != null) ...[
              const SizedBox(width: 8),
              Flexible(child: Text(date(r.date!), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('caption').copyWith(color: t.textMuted))),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// "Write a review" sheet: rating + text. Pops with the [ReviewSubmitResult] on success.
class ReviewForm extends ConsumerStatefulWidget {
  const ReviewForm({super.key, required this.productId});
  final int productId;
  @override
  ConsumerState<ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends ConsumerState<ReviewForm> {
  final _text = TextEditingController();
  int _rating = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating < 1) {
      setState(() => _error = ct(context, 'ratingRequired'));
      return;
    }
    if (_text.text.trim().length < 3) {
      setState(() => _error = ct(context, 'reviewTooShort'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(catalogRepositoryProvider).submitReview(widget.productId, rating: _rating, content: _text.text.trim());
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException
          ? (e.status == 409 ? ct(context, 'reviewDuplicate') : (e.status == 403 ? (e.message.isNotEmpty ? e.message : ct(context, 'reviewNotAllowed')) : errorText(context, e)))
          : errorText(context, e);
      setState(() {
        _busy = false;
        _error = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 20, end: 20, top: 12, bottom: 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: BlockHeading(ct(context, 'writeReview'), variant: 'title')),
            RoundIconButton(icon: AppIcons.closeRounded, label: ct(context, 'close'), background: t.background, onTap: () => Navigator.of(context).maybePop()),
          ]),
          const SizedBox(height: 12),
          Text(ct(context, 'yourRating'), style: t.text('label').copyWith(color: t.textColor)),
          const SizedBox(height: 4),
          Row(children: [
            for (var i = 1; i <= 5; i++)
              Semantics(
                button: true,
                onTap: _busy ? null : () => setState(() => _rating = i),
                selected: _rating == i,
                label: cn(context, 'starN', i),
                excludeSemantics: true,
                child: InkResponse(
                  onTap: _busy ? null : () => setState(() => _rating = i),
                  radius: 24,
                  child: SizedBox(width: kTap + 4, height: kTap + 4, child: AppIcon(i <= _rating ? AppIcons.starRounded : AppIcons.starOutlineRounded, size: 34, color: i <= _rating ? t.rating : t.border)),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            enabled: !_busy,
            minLines: 4,
            maxLines: 8,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            style: t.text('body').copyWith(color: t.textColor),
            decoration: InputDecoration(
              labelText: ct(context, 'yourReview'),
              hintText: ct(context, 'reviewHint'),
              alignLabelWithHint: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: t.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: t.primary, width: 1.5)),
            ),
          ),
          if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: t.text('bodySmall').copyWith(color: t.error))),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(minimumSize: Size(kTap, t.buttonHeight < kTap ? kTap : t.buttonHeight), backgroundColor: t.primary, foregroundColor: t.onPrimary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)), textStyle: t.text('button')),
            child: _busy ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.onPrimary)) : Text(ct(context, 'submit')),
          ),
        ]),
      ),
    );
  }
}
