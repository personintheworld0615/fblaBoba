import 'package:flutter_test/flutter_test.dart';

import 'package:fbla/fluid/drinks.dart';

void main() {
  test('the drink list matches the six reference cups', () {
    expect(drinks.map((drink) => drink.name), [
      'Brown sugar',
      'Taro',
      'Thai tea',
      'Strawberry',
      'Matcha',
      'Milk tea',
    ]);
  });
}
