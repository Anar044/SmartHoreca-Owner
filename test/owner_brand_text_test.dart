import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/core/owner_brand_text.dart';

void main() {
  test('product variants and old diagnostic codes use the public brand', () {
    for (final name in ['IIKO_BROKER_TARGET_DENIED', 'iikoChain',
      'i\u200biKo', 'ｉｉｋｏ', 'Иико', 'Айико']) {
      expect(ownerBrandText(name), 'Smart Horeca');
    }
    expect(ownerBrandErrorCode('IIKO_BROKER_TARGET_DENIED'), 'SH_BROKER_TARGET_DENIED');
    expect(ownerBrandErrorCode('TOKEN_REQUIRED'), 'TOKEN_REQUIRED');
  });

  test('cached display data is branded while IDs and filter values stay usable', () {
    final data = ownerBrandPayload({
      'restaurants': [{'id': 'iiko-id', 'name': 'iiko Restaurant'}],
      'columns': [{'name': 'iikoField', 'title': 'iiko Office'}],
      'values': [{'value': 'iiko raw', 'label': 'iiko raw'}],
    });
    expect(data['restaurants'], [{'id': 'iiko-id', 'name': 'Smart Horeca Restaurant'}]);
    expect(data['columns'], [{'name': 'iikoField', 'title': 'Smart Horeca'}]);
    expect(data['values'], [{'value': 'iiko raw', 'label': 'Smart Horeca raw'}]);
  });
}
