import 'package:flutter_test/flutter_test.dart';
import 'package:smart_horeca_owner/screens/owner_control.dart';

void main() {
  test('sales thresholds and check denominator', () {
    Map metric(num a, num b) => {
          'comparableCount': 1,
          'total': {'current': a, 'comparison': b}
        };
    List<String> review(int n) => salesReview({
          'metrics': {'revenue': metric(85, 100), 'checks': metric(n, 10)}
        }, 15, 10);
    expect(review(10).first, isNot(contains('↓')));
    expect(review(10).last, contains('↓'));
    expect(review(0).last, contains('нет сопоставимых'));
    expect(salesReview({}, 15, 10).first, contains('нет сопоставимых'));
  });
}
