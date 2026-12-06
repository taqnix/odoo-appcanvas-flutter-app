// The screen dock (docs/CART_CHECKOUT_LAYOUTS.md §6, `checkout.flow.stickyPlaceOrder`): a block in the scrolling body that needs a
// bar fixed to the bottom of ITS SCREEN (total + "Place order") hands that bar to the dock; the screen host draws the dock in the
// Scaffold's bottom slot, above the screen's own `bottom` region. The body shrinks by the bar's height (so nothing is hidden behind
// it), the safe area is applied once, and a block without a dock around it (a preview, a test) is told so and draws its bar in the flow.
//
// Only a screen that contains such a block gets a dock (`nodeUsesDock`): every other screen is built exactly as before.
import 'package:flutter/material.dart';

import '../contracts.dart';

/// Block types that dock a bar, with the prop that asks for it.
const Map<String, String> kDockingBlocks = {'checkout.flow': 'stickyPlaceOrder'};

final Expando<bool> _usesDockCache = Expando<bool>('usesDock');

/// true when [n] (or a descendant) is a block that docks a bar (own props or tablet override ask for it).
bool nodeUsesDock(Node n) => _usesDockCache[n] ??= _nodeUsesDock(n);

bool _nodeUsesDock(Node n) {
  final prop = kDockingBlocks[n.type];
  if (prop != null) {
    if (n.props[prop] == true) return true;
    final tablet = n.responsive?['tablet'];
    if (tablet is Map && tablet['props'] is Map && (tablet['props'] as Map)[prop] == true) return true;
  }
  return n.children.any(nodeUsesDock) || n.slots.values.any((l) => l.any(nodeUsesDock));
}

/// The bars blocks have handed over, keyed by their owner. Mutate it outside a build (post-frame / event handlers).
class ScreenDock extends ChangeNotifier {
  final Map<Object, Widget> _entries = {};
  bool _disposed = false;

  List<Widget> get entries => List.unmodifiable(_entries.values);
  bool get isEmpty => _entries.isEmpty;

  void put(Object owner, Widget bar) {
    if (_disposed) return;
    _entries[owner] = bar;
    notifyListeners();
  }

  void remove(Object owner) {
    if (_disposed || _entries.remove(owner) == null) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Makes the screen's [ScreenDock] reachable from the blocks of its body.
class ScreenDockScope extends InheritedWidget {
  const ScreenDockScope({super.key, required this.dock, required super.child});
  final ScreenDock dock;

  /// the dock of the enclosing screen, or null when the block is not inside one that has a dock
  static ScreenDock? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<ScreenDockScope>()?.dock;

  @override
  bool updateShouldNotify(ScreenDockScope old) => dock != old.dock;
}

/// The Scaffold's bottom slot of a screen with a dock: the docked bars stacked on top of the screen's own `bottom` region (null = none).
/// While the on-screen keyboard is up the bars are not drawn (they would sit on, or be covered by, the keyboard and take room from the
/// field being typed in); they come back when it goes away.
class DockedBottom extends StatelessWidget {
  const DockedBottom({super.key, required this.dock, this.below});
  final ScreenDock dock;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: dock,
      builder: (context, _) {
        final bars = dock.entries;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        if (bars.isEmpty || keyboard) return below ?? const SizedBox.shrink();
        final t = context.tokens;
        Widget stack = Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: bars),
        );
        // the bottom region (if any) already handles the safe area
        if (below == null) stack = SafeArea(top: false, child: stack);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(decoration: BoxDecoration(color: t.background, border: Border(top: BorderSide(color: t.border))), child: stack),
            ?below,
          ],
        );
      },
    );
  }
}
