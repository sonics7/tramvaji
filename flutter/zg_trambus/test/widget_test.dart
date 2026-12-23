import 'package:flutter_test/flutter_test.dart';
import 'package:zg_trambus/data.dart';

void main() {
  test('osnovne pomoćne funkcije', () {
    expect(Settings().groups.length, 2);
    expect(norm('Središće'), 'sredisce');
    expect(hmSec(25 * 3600 + 5 * 60), '01:05');
  });
}
