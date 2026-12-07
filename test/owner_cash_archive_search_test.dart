import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_state.dart';
import 'package:smart_horeca_owner/core/owner_theme.dart';
import 'package:smart_horeca_owner/screens/owner_cash_archive.dart';

void main() {
  for (final size in [const Size(375, 812), const Size(844, 390)]) {
    testWidgets('archive search works at ${size.width} × ${size.height}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final owner = OwnerState();
      addTearDown(owner.dispose);
      await tester.pumpWidget(
        OwnerScope(
          state: owner,
          child: MaterialApp(
            theme: size.width == 375 ? OwnerPalette.light : OwnerPalette.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const OwnerCashArchiveScreen(search: true),
          ),
        ),
      );
      expect(find.text('Поиск по архиву'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Номер чека'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Номер смены'), findsOneWidget);
      final amount = find.widgetWithText(ChoiceChip, 'Сумма');
      await tester.ensureVisible(amount);
      await tester.tap(amount);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).keyboardType,
        const TextInputType.numberWithOptions(decimal: true, signed: true),
      );
      await tester.enterText(find.byType(TextField), '26,40');
      await tester.pump();
      expect(find.byTooltip('Очистить поиск'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Очистить поиск'));
      await tester.tap(find.byTooltip('Очистить поиск'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
