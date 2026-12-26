import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/services/csv_transfer_service.dart';
import 'package:ledger_app/state/app_state.dart';
import 'package:ledger_app/theme/app_theme.dart';
import 'package:ledger_app/ui/pages/mine_page.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;
  late AppState state;
  var opened = false;

  Future<void> openState() async {
    tmp = await Directory.systemTemp.createTemp('ledger_app_name_test_');
    final store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    state = AppState(store: store);
    await state.init();
    opened = true;
  }

  tearDown(() async {
    if (!opened) return;
    opened = false;
    state.dispose();
    await state.store.db.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('app name defaults to 爱记账, only preset names are accepted', () async {
    await openState();
    expect(state.appName, '爱记账');

    expect(await state.updateAppName('   '), isNotNull);
    expect(await state.updateAppName('随便乱写'), isNotNull);
    expect(state.appName, '爱记账');

    expect(await state.updateAppName('Aileen'), isNull);
    expect(state.appName, 'Aileen');
    expect(await state.store.getMeta(AppState.appNameMetaKey), 'Aileen');

    // A fresh state (app restart) loads the saved name.
    final reopened = AppState(store: state.store);
    await reopened.init();
    expect(reopened.appName, 'Aileen');
    expect(reopened.updateAppName(''), completes);
    await reopened.updateAppName('爱记账');
    reopened.dispose();
  });

  test('CSV export file name and subject follow the custom app name', () async {
    await openState();
    const range = CsvExportRange.all;
    final at = DateTime(2026, 12, 22, 17, 30);
    expect(
      csvExportFileName(
        ledgerName: '我的账本',
        range: range,
        at: at,
        appName: state.appName,
      ),
      '爱记账-我的账本-全部账单-20261222-1730.csv',
    );
    await state.updateAppName('Aileen');
    expect(
      csvExportFileName(
        ledgerName: '我的账本',
        range: range,
        at: at,
        appName: state.appName,
      ),
      'Aileen-我的账本-全部账单-20261222-1730.csv',
    );
  });

  testWidgets('Mine page app name card opens dialog and switches preset name',
      (tester) async {
    await tester.runAsync(openState);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: MinePage()),
        ),
      ),
    );
    await tester.pump();
    expect(state.appName, '爱记账');

    // Scroll to the app name entry under 「我的」.
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('应用名称'), 300,
        scrollable: scrollable);
    await tester.pump();
    expect(find.textContaining('当前：爱记账'), findsOneWidget);

    await tester.tap(find.text('应用名称'));
    await tester.pumpAndSettle();
    expect(find.text('应用名称'), findsWidgets);

    // Choose the "Aileen" preset button.
    await tester.tap(find.byKey(const ValueKey('app-name-option-Aileen')));
    // Saving goes through sqflite, which needs real async in a widget test.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(state.appName, 'Aileen');
    expect(find.textContaining('当前：Aileen'), findsOneWidget);
    expect(find.textContaining('Aileen · 版本'), findsOneWidget);
  });
}
