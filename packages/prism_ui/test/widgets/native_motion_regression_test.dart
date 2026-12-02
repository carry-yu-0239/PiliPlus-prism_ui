import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderBox, SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _items = [
  NavigationDockDestination(glyph: Glyph([GlyphCircle(12, 12, 4)]), label: 'First'),
  NavigationDockDestination(
    glyph: Glyph([GlyphCircle(12, 12, 5)]),
    label: 'Second',
    badge: SizedBox(key: Key('unread-badge'), width: 8, height: 8),
    semanticLabel: 'Second unread',
  ),
  NavigationDockDestination(glyph: Glyph([GlyphCircle(12, 12, 6)]), label: 'Third'),
];

const _selection = 'HapticFeedbackType.selectionClick';
const _impact = 'HapticFeedbackType.lightImpact';

List<Object?> _recordHaptics(WidgetTester tester) {
  final calls = <Object?>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

class _Policy {
  final reduced = ValueNotifier(false);
  final haptics = ValueNotifier(true);

  Widget wrap(BuildContext context, Widget? child) => ListenableBuilder(
    listenable: Listenable.merge([reduced, haptics]),
    builder: (_, _) => PrismMotionScope(
      reduceMotion: reduced.value,
      hapticsEnabled: haptics.value,
      child: child!,
    ),
  );

  void dispose() {
    reduced.dispose();
    haptics.dispose();
  }
}

class _DockHarness {
  final policy = _Policy();
  final selected = <int>[];
  final reselected = <int>[];
  int current = 0;

  Future<void> pump(WidgetTester tester) async {
    addTearDown(policy.dispose);
    await tester.pumpWidget(HostApp(
      builder: policy.wrap,
      home: Center(
        child: StatefulBuilder(builder: (_, setState) => NavigationDock(
          destinations: _items,
          selectedIndex: current,
          onSelected: (index) {
            selected.add(index);
            setState(() => current = index);
          },
          onReselected: reselected.add,
          onActivationFeedback: HapticFeedback.lightImpact,
        )),
      ),
    ));
  }

  Offset position(WidgetTester tester, String label) =>
      tester.getCenter(find.text(label));

  Future<void> keyActivate(WidgetTester tester, String label) async {
    // Focus the real destination, then exercise WidgetsApp's key shortcut.
    Focus.of(tester.element(find.text(label))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('Dock: touch, keyboard, semantics and mouse share exactly one activation', (tester) async {
    final calls = _recordHaptics(tester);
    final dock = _DockHarness();
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await dock.pump(tester);
    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    await dock.keyActivate(tester, 'Third');
    await dock.keyActivate(tester, 'Third');
    final node = tester.getSemantics(find.bySemanticsLabel('Second unread'));
    tester.binding.pipelineOwner.semanticsOwner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    final mouse = await tester.startGesture(dock.position(tester, 'Second'), kind: PointerDeviceKind.mouse);
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(dock.selected, [1, 2, 1]);
    expect(dock.reselected, [2, 1]);
    expect(calls, List.filled(5, _impact));
    expect(find.byKey(const Key('unread-badge')), findsOneWidget);
  });

  testWidgets('Dock: crossing feedback occurs on preview, not again on commit', (tester) async {
    final calls = _recordHaptics(tester);
    final dock = _DockHarness();
    await dock.pump(tester);
    final first = dock.position(tester, 'First');
    final second = dock.position(tester, 'Second');
    final third = dock.position(tester, 'Third');
    final gesture = await tester.startGesture(first);
    await gesture.moveTo(second, timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    expect(calls, [_selection]);
    expect(dock.selected, isEmpty);
    await gesture.moveTo(third, timeStamp: const Duration(milliseconds: 200));
    await tester.pump();
    expect(calls, [_selection, _selection]);
    expect(dock.selected, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(dock.selected, [2]);
    expect(calls, [_selection, _selection]);
    // A new keyboard activation must not inherit the drag's suppression.
    await dock.keyActivate(tester, 'Third');
    expect(dock.reselected, [2]);
    expect(calls, [_selection, _selection, _impact]);
  });

  testWidgets('Dock: fling changes the terminal destination with no extra activation impact', (tester) async {
    final calls = _recordHaptics(tester);
    final dock = _DockHarness();
    await dock.pump(tester);
    final first = dock.position(tester, 'First');
    final second = dock.position(tester, 'Second');
    final gesture = await tester.startGesture(first);
    for (final (fraction, ms) in [(0.2, 10), (0.6, 20), (1.0, 30)]) {
      await gesture.moveTo(Offset.lerp(first, second, fraction)!, timeStamp: Duration(milliseconds: ms));
    }
    await tester.pump();
    expect(dock.selected, isEmpty);
    expect(calls, [_selection]);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(dock.selected, [2]);
    expect(calls, [_selection, _selection]);
  });

  testWidgets('Dock: drag back and pointer cancellation never commit; second pointer ignored', (tester) async {
    final calls = _recordHaptics(tester);
    final dock = _DockHarness();
    await dock.pump(tester);
    final first = dock.position(tester, 'First');
    final second = dock.position(tester, 'Second');
    final third = dock.position(tester, 'Third');
    final primary = await tester.startGesture(first);
    final extra = await tester.startGesture(third, pointer: 42);
    await extra.up();
    await primary.moveTo(second, timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    await primary.moveTo(first, timeStamp: const Duration(milliseconds: 200));
    await tester.pump();
    await primary.up();
    await tester.pumpAndSettle();
    expect(dock.selected, isEmpty);
    expect(dock.reselected, isEmpty);
    expect(calls, [_selection, _selection]);
    final cancel = await tester.startGesture(first);
    await cancel.moveTo(third, timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    await cancel.cancel();
    await tester.pumpAndSettle();
    expect(dock.selected, isEmpty);
    expect(dock.reselected, isEmpty);
    expect(calls, [_selection, _selection, _selection]);
  });

  testWidgets('Dock: haptics disabled and re-enabled live for all activation paths', (tester) async {
    final calls = _recordHaptics(tester);
    final dock = _DockHarness();
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    dock.policy.haptics.value = false;
    await dock.pump(tester);
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    await dock.keyActivate(tester, 'Second');
    final node = tester.getSemantics(find.bySemanticsLabel('Second unread'));
    tester.binding.pipelineOwner.semanticsOwner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(dock.position(tester, 'Second'));
    await gesture.moveTo(dock.position(tester, 'Third'), timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(dock.selected, [1, 2]);
    expect(dock.reselected, [0, 1]);
    expect(calls, isEmpty);
    dock.policy.haptics.value = true;
    await tester.pump();
    await dock.keyActivate(tester, 'Third');
    expect(calls, [_impact]);
  });

  testWidgets('ElasticPress: standard trajectory retains native 311/.593 spring', (tester) async {
    const target = Key('press-target');
    await tester.pumpWidget(const HostApp(
      home: Center(child: ElasticPress(child: SizedBox(key: target, width: 160, height: 60))),
    ));
    double lift() => ElasticPress.liftOf(tester.renderObject<RenderBox>(find.byKey(target)));
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(target)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final spring = SpringSimulation(
      SpringDescription.withDampingRatio(mass: 1, stiffness: 311, ratio: 0.593),
      0, 1, 0,
    );
    expect(lift(), closeTo(spring.x(0.05), 0.005));
    expect(lift(), greaterThan(0));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(lift(), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('ElasticPress: reduced while held clears deformation and release stays idle', (tester) async {
    final policy = _Policy();
    addTearDown(policy.dispose);
    const target = Key('press-target');
    await tester.pumpWidget(HostApp(
      builder: policy.wrap,
      home: const Center(child: ElasticPress(child: SizedBox(key: target, width: 160, height: 60))),
    ));
    double lift() => ElasticPress.liftOf(tester.renderObject<RenderBox>(find.byKey(target)));
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(target)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(lift(), greaterThan(0));
    policy.reduced.value = true;
    await tester.pump();
    expect(lift(), 0);
    await gesture.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(lift(), 0);
    policy.reduced.value = false;
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(lift(), 0);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dock: switching reduced mid-drag keeps business commit and removes active tickers', (tester) async {
    final dock = _DockHarness();
    dock.policy.haptics.value = false;
    await dock.pump(tester);
    final first = dock.position(tester, 'First');
    final third = dock.position(tester, 'Third');
    final gesture = await tester.startGesture(first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    dock.policy.reduced.value = true;
    await tester.pump();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await gesture.moveTo(third, timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    expect(dock.selected, isEmpty);
    await gesture.up();
    await tester.pump();
    await tester.pump();
    expect(dock.selected, [2]);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Popup: hot haptic gating covers crossing and submenu dwell without losing result', (tester) async {
    final calls = _recordHaptics(tester);
    final policy = _Policy();
    policy.haptics.value = false;
    addTearDown(policy.dispose);
    late PopupOpen open;
    final picked = <String>[];
    await tester.pumpWidget(HostApp(
      builder: policy.wrap,
      home: HostScaffold(body: Center(child: PopupAnchor(
        targetBuilder: (callback) {
          open = callback;
          return const SizedBox(width: 40, height: 40);
        },
        popupBuilder: (_) => PopupMenu(items: [
          PopupMenuItem(label: 'other', onPressed: () => picked.add('other')),
          PopupMenuItem(label: 'parent', subItems: [
            PopupMenuItem(label: 'child', onPressed: () => picked.add('child')),
          ]),
        ]),
      ))),
    ));
    open();
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(find.text('other')));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('parent')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, isEmpty);
    policy.haptics.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('child'), findsOneWidget);
    expect(calls, [_selection]);
    policy.haptics.value = false;
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('child')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(calls, [_selection]);
    expect(picked, ['child']);
    expect(find.text('child'), findsNothing);
  });

  testWidgets('Popup: reduced during submenu fold removes the old level and permits reopening', (tester) async {
    final policy = _Policy();
    addTearDown(policy.dispose);
    late PopupOpen open;
    await tester.pumpWidget(HostApp(
      builder: policy.wrap,
      home: HostScaffold(body: Center(child: PopupAnchor(
        targetBuilder: (callback) {
          open = callback;
          return const SizedBox(width: 40, height: 40);
        },
        popupBuilder: (_) => const PopupMenu(items: [
          PopupMenuItem(label: 'parent', subItems: [
            PopupMenuItem(label: 'child'),
          ]),
        ]),
      ))),
    ));
    open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('parent'));
    await tester.pumpAndSettle();
    expect(find.text('child'), findsOneWidget);
    await tester.tap(find.text('parent').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    policy.reduced.value = true;
    await tester.pump();
    await tester.pump();
    expect(find.text('child'), findsNothing);
    await tester.tap(find.text('parent'));
    await tester.pumpAndSettle();
    expect(find.text('child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SnapSheet: reduced during a detent spring reaches the same stop and preserves typed result', (tester) async {
    final policy = _Policy();
    addTearDown(policy.dispose);
    final navigator = GlobalKey<NavigatorState>();
    const handle = Key('sheet-probe');
    await tester.pumpWidget(HostApp(
      navigatorKey: navigator,
      builder: policy.wrap,
      home: const SizedBox.expand(),
    ));
    final route = SnapSheetRoute<String>(
      detents: const [0.4, 0.8],
      sheetBarrierColor: const Color(0x66000000),
      barrierLabel: 'Dismiss sheet',
      builder: (_, _) => const Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          key: handle,
          width: 100,
          height: 60,
          child: ColoredBox(color: Color(0xFF123456)),
        ),
      ),
    );
    String? result;
    navigator.currentState!.push(route).then((value) => result = value);
    await tester.pumpAndSettle();
    double top() => tester.getTopLeft(find.byKey(handle)).dy;
    void wheel(double dy, int ms) => tester.sendEventToBinding(PointerScrollEvent(
      position: tester.getCenter(find.byKey(handle)),
      scrollDelta: Offset(0, dy),
      timeStamp: Duration(milliseconds: ms),
    ));
    final low = top();
    wheel(100, 1000);
    await tester.pumpAndSettle();
    final high = top();
    expect(high, lessThan(low - 50));
    wheel(-100, 2000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(top(), greaterThan(high));
    expect(top(), lessThan(low));
    policy.reduced.value = true;
    await tester.pump();
    await tester.pump();
    expect(top(), closeTo(low, 1));
    expect(tester.binding.transientCallbackCount, 0);
    wheel(100, 3000);
    await tester.pump();
    await tester.pump();
    expect(top(), closeTo(high, 1));
    expect(tester.binding.transientCallbackCount, 0);
    navigator.currentState!.pop('accepted');
    await tester.pumpAndSettle();
    expect(result, 'accepted');
    expect(find.byKey(handle), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
