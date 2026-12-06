// Pure pin computation of the pinned (sticky) blocks (docs/QUICKCOMMERCE.md §12): pinning, stacking, release, push-off, the limit of three.
import 'package:appcanvas_app/engine/screen/pin_math.dart';
import 'package:flutter_test/flutter_test.dart';

PinItem item(String id, double top, double height, {double? limit}) => PinItem(id: id, top: top, height: height, bottomLimit: limit);

void main() {
  group('computePinned', () {
    test('nothing in flow above the pin line: nothing is pinned', () {
      expect(computePinned([item('a', 100, 56), item('b', 300, 56)], 0), isEmpty);
      expect(computePinned(const [], 0), isEmpty);
    });

    test('an item pins once its top is above the pin line, at the pin line (status bar / app bar offset included)', () {
      expect(computePinned([item('a', -1, 56)], 0), [const Pinned('a', 0)]);
      expect(computePinned([item('a', 40, 56)], 47), [const Pinned('a', 47)]);
      expect(computePinned([item('a', 47, 56)], 47), isEmpty, reason: 'exactly at the pin line it is still in flow');
      expect(computePinned([item('a', 46.99, 56)], 47), [const Pinned('a', 47)]);
    });

    test('a node stays pinned for the rest of the screen (no bottom release)', () {
      expect(computePinned([item('a', -5000, 56)], 47), [const Pinned('a', 47)]);
    });

    test('released again when the in-flow node is back at the pin line', () {
      expect(computePinned([item('a', -10, 56)], 47), hasLength(1));
      expect(computePinned([item('a', 47, 56)], 47), isEmpty);
      expect(computePinned([item('a', 200, 56)], 47), isEmpty);
    });

    test('pinned items stack downwards in document order, each below the previous one', () {
      final out = computePinned([item('a', -100, 56), item('b', -50, 44), item('c', -1, 30)], 47);
      expect(out, [const Pinned('a', 47), const Pinned('b', 103), const Pinned('c', 147)]);
    });

    test('an item that is not pinned does not take room in the stack', () {
      final out = computePinned([item('a', -100, 56), item('b', 400, 44), item('c', -1, 30)], 0);
      expect(out, [const Pinned('a', 0), const Pinned('c', 56)]);
    });

    test('the order of the list is the document order: it decides the stack, not the top values', () {
      final out = computePinned([item('late', -1, 20), item('early', -300, 30)], 0);
      expect(out.map((p) => p.id), ['late', 'early']);
      expect(out.map((p) => p.y), [0, 20]);
    });

    test('at most 3 take part (the first three of the list win), the extras are ignored even when they would be pinned', () {
      final items = [for (var i = 0; i < 5; i++) item('i$i', -100.0 - i, 10)];
      final out = computePinned(items, 0);
      expect(out.map((p) => p.id), ['i0', 'i1', 'i2']);
      expect(computePinned(items, 0, max: 2).map((p) => p.id), ['i0', 'i1']);
      expect(computePinned(items, 0, max: 5), hasLength(5));
      // the third of the document counts even when the first two are not pinned
      final late = [item('a', 500, 10), item('b', 600, 10), item('c', -9, 10), item('d', -8, 10)];
      expect(computePinned(late, 0).map((p) => p.id), ['c']);
      expect(computePinned(items, 0, max: 0), isEmpty);
      expect(computePinned(items, 0, max: -3), isEmpty);
    });

    group('push-off (tabs.stickyBar)', () {
      test('while the end of the tabs is far away the bar sits at the pin line', () {
        expect(computePinned([item('tabs', -200, 48, limit: 800)], 47), [const Pinned('tabs', 47)]);
        expect(computePinned([item('tabs', -200, 48, limit: 47 + 48)], 47), [const Pinned('tabs', 47)], reason: 'bottom exactly at pin line + bar height: not pushed yet');
      });

      test('as the end approaches the bar is pushed up with it', () {
        final out = computePinned([item('tabs', -200, 48, limit: 47 + 30)], 47);
        expect(out, [const Pinned('tabs', 29, 18)]);
        expect(out.single.y + 48, 47 + 30, reason: 'the bar bottom is the limit');
      });

      test('released once the end of the tabs is at the pin line (pushed out of sight)', () {
        expect(computePinned([item('tabs', -500, 48, limit: 47)], 47), isEmpty);
        expect(computePinned([item('tabs', -500, 48, limit: 10)], 47), isEmpty);
        expect(computePinned([item('tabs', -500, 48, limit: 47 + 1)], 47), [const Pinned('tabs', 0, 47)]);
      });

      test('a bar below another pinned item is pushed from its stacked position and the items after it follow it up', () {
        final items = [item('search', -100, 56), item('tabs', -300, 48, limit: 0 + 56 + 20), item('after', -1, 10)];
        final out = computePinned(items, 0);
        expect(out[0], const Pinned('search', 0));
        expect(out[1], const Pinned('tabs', 28, 28));
        expect(out[2], const Pinned('after', 76), reason: 'right below the pushed bar');
      });

      test('pushed out completely behind what is stacked above it: dropped, the stack below does not leave a hole', () {
        final items = [item('search', -100, 56), item('tabs', -300, 48, limit: 56), item('after', -1, 10)];
        expect(computePinned(items, 0), [const Pinned('search', 0), const Pinned('after', 56)]);
      });

      test('a non-finite limit is ignored (the item is a plain pinned node)', () {
        expect(computePinned([item('a', -10, 20, limit: double.infinity)], 0), [const Pinned('a', 0)]);
        expect(computePinned([item('a', -10, 20, limit: double.nan)], 0), [const Pinned('a', 0)]);
      });
    });

    test('garbage in, nothing out: NaN / infinite numbers and non-positive heights are skipped, nothing throws', () {
      expect(computePinned([item('a', double.nan, 10), item('b', -5, double.nan), item('c', -5, 0), item('d', -5, -4), item('e', double.negativeInfinity, 10)], 0), isEmpty);
      expect(computePinned([item('a', -5, 10)], double.nan), isEmpty);
      expect(computePinned([item('a', -5, 10)], double.infinity), isEmpty);
    });

    test('Pinned has value equality', () {
      expect(const Pinned('a', 1, 2), const Pinned('a', 1, 2));
      expect(const Pinned('a', 1, 2) == const Pinned('a', 1, 3), isFalse);
      expect(const Pinned('a', 1, 2).hashCode, const Pinned('a', 1, 2).hashCode);
    });
  });
}
