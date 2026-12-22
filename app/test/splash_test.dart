import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/main.dart';

void main() {
  testWidgets('splash shows logo, name, tagline and loading dots',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LedgerSplash()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('splash-logo')), findsOneWidget);
    expect(find.text('爱记账'), findsOneWidget);
    expect(find.text('3 秒记一笔 · 把日子记清楚'), findsOneWidget);
    expect(find.text('个人账本 · 家庭共享'), findsOneWidget);
    // Warm cream background, matching the native launch screen.
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFFFBF3EA));
    // The loading indicator is animating (not a static screen).
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('splash error state explains why startup failed',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LedgerSplash(error: 'database is locked')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('启动失败'), findsOneWidget);
    expect(find.textContaining('database is locked'), findsOneWidget);
  });

  testWidgets('splash fits a narrow phone screen without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: LedgerSplash()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('爱记账'), findsOneWidget);
  });
}