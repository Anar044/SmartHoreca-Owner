import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_state.dart';
import 'package:smart_horeca_owner/screens/auth_screens.dart';

void main() {
  testWidgets('The picker marks the current organization and lets you return',
      (tester) async {
    final owner = OwnerState()
      ..live = true
      ..stage = OwnerStage.shell
      ..workspaceId = 'first'
      ..workspaceName = 'First restaurant group'
      ..workspaces = [
        {'id': 'first', 'name': 'First restaurant group'},
        {'id': 'second', 'name': 'Second restaurant group'},
      ]
      ..summary = {
        'metrics': {'revenue': 340}
      };
    addTearDown(owner.dispose);

    await tester.pumpWidget(OwnerScope(
      state: owner,
      child: const MaterialApp(home: OwnerWorkspaceSelectScreen()),
    ));
    await owner.showWorkspaceSwitcher();
    await tester.pump();

    expect(owner.stage, OwnerStage.workspaces);
    expect(find.text('Текущая организация'), findsOneWidget);
    expect(find.text('Second restaurant group'), findsOneWidget);

    await tester.tap(find.text('First restaurant group'));
    await tester.pump();

    expect(owner.stage, OwnerStage.shell);
    expect(owner.workspaceId, 'first');
    expect(owner.summary?['metrics']['revenue'], 340);
  });

  test('A failed switch leaves the authorized workspace data intact', () async {
    final owner = OwnerState()
      ..live = true
      ..stage = OwnerStage.shell
      ..workspaceId = 'first'
      ..restaurantIdsByName = {'First restaurant': 'restaurant-1'}
      ..selectedRestaurants = {'First restaurant'}
      ..workspaces = [
        {'id': 'first', 'name': 'First restaurant group'},
        {'id': 'second', 'name': 'Second restaurant group'},
      ];
    addTearDown(owner.dispose);

    // This test runs without live service credentials.
    await owner.showWorkspaceSwitcher();
    await owner.chooseWorkspace('second');

    expect(owner.error, isNotNull);
    expect(owner.stage, OwnerStage.workspaces);
    expect(owner.workspaceId, 'first');
    expect(owner.selectedRestaurantIds, {'restaurant-1'});
    owner.cancelWorkspaceSwitch();
    expect(owner.stage, OwnerStage.shell);
    expect(owner.error, isNull);
  });
}
