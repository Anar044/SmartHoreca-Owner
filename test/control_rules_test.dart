import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/control_rules.dart';

void main() {
  test('chat drafts a scoped rule without mutating the saved profile', () {
    final original = {
      'limits': [10, 15, 10, 35],
      'enabled': true,
      'zone': 'Asia/Baku',
      'categories': [
        {'name': 'Бургеры', 'limit': 40}
      ],
      'rules': {'cash': 7}
    };
    final draft =
        parseControlCommand('Лимит себестоимости Бургеры 35%', original)!;
    expect(draft.settings['categories'].single['limit'], 35);
    expect((original['categories'] as List).single['limit'], 40);
    expect(draft.settings['rules']['cash'], 7);
    expect(
        parseControlCommand('Установи рост закупочных цен 8%', original)!
            .settings['limits'][0],
        8);
    expect(
        parseControlCommand('Сводка в 09:00', original)!.settings['rules']
            ['hour'],
        9);
    expect(
        parseControlCommand('Выключи контроль', original)!.settings['enabled'],
        false);
    expect(
        parseControlCommand('Касса 6 операций', original)!.settings['rules']
            ['cash'],
        6);
    expect(
        parseControlCommand('Порог списаний 3%', original)!.settings['rules']
            ['writeoff'],
        3);
  });
  test('ordinary questions and invalid parameters never edit settings', () {
    for (final msg in [
      'Как изменилась себестоимость?',
      'Порог списаний 101%',
      'Сводка в 25:00',
      'Касса 7%',
      'Падение выручки 0%'
    ]) {
      expect(parseControlCommand(msg, null), isNull);
    }
  });
}
