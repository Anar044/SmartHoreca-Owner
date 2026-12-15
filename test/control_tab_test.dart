import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_state.dart';
import 'package:smart_horeca_owner/core/owner_theme.dart';
import 'package:smart_horeca_owner/screens/owner_shell.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('control drill down and category editing: dark=$dark',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(dark ? 320 : 390, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final state = OwnerState()..tabIndex = 4;
      await t.pumpWidget(OwnerScope(
          state: state,
          child: MaterialApp(
              theme: dark ? OwnerPalette.dark : OwnerPalette.light,
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(dark ? 1.2 : 1)),
                  child: child!),
              home: const OwnerShell())));
      await t.pumpAndSettle();
      expect(find.text('AI Контроль'), findsOneWidget);
      expect(find.text('Кола'), findsNothing);
      await t.tap(find.text('Склад'));
      await t.pumpAndSettle();
      expect(find.text('Кола'), findsOneWidget);
      await t.tap(find.byIcon(Icons.close));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.tune_rounded));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Добавить категорию'));
      await t.pumpAndSettle();
      await t.tap(find.text('Добавить категорию'));
      await t.pumpAndSettle();
      await t.tap(find.text('Сохранить настройки'));
      await t.pumpAndSettle();
      expect(find.text('Введите название'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).at(8), 'Бургеры');
      await t.tap(find.text('Сохранить настройки'));
      await t.pumpAndSettle();
      expect(find.text('AI Контроль'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
