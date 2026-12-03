import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_state.dart';
import 'package:smart_horeca_owner/core/owner_theme.dart';
import 'package:smart_horeca_owner/ui/owner_pos_item_print_time.dart';

void main() {
  testWidgets('each order line displays the register time or a dash', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final owner = OwnerState();
    addTearDown(owner.dispose);
    await tester.pumpWidget(OwnerScope(
      state: owner,
      child: MaterialApp(
        theme: OwnerPalette.dark,
        home: const Scaffold(body: Column(children: [
          OwnerPosItemPrintTime('2026-12-02T23:45:30.1234567+04:00'),
          OwnerPosItemPrintTime('2026-12-03T00:02:00'),
          OwnerPosItemPrintTime(null),
          OwnerPosItemPrintTime('0001-01-01T00:00:00'),
        ])),
      ),
    ));
    expect(find.text('Пробито · 02.12.2026 23:45'), findsOneWidget);
    expect(find.text('Пробито · 03.12.2026 00:02'), findsOneWidget);
    expect(find.text('Пробито · —'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
