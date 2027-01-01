import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/widgets/bottom_inset_tint.dart';

const _barColor = Color(0xFF10182E);

Widget _app() => MaterialApp(
  navigatorObservers: [pageRouteObserver],
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('detail')),
          ),
        ),
        child: const Text('open'),
      ),
      bottomNavigationBar: const BottomInsetTint(
        color: _barColor,
        child: SizedBox(height: 80),
      ),
    ),
  ),
);

void main() {
  tearDown(() => bottomInsetTint.value = null);

  testWidgets('iOS: tab page tints the strip, covering page clears it', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(bottomInsetTint.value, _barColor);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(bottomInsetTint.value, isNull);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(bottomInsetTint.value, _barColor);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(bottomInsetTint.value, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: strip keeps the page colour', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(bottomInsetTint.value, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
