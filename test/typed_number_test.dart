import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/typed_number.dart';

void main() {
  test('a point or one comma, and nothing else', () {
    expect(
      [
        for (final it in ['3.5', '3,5', ' 0,25 ', ',5', '.5', '-1,5', '1500', '1.500', '12,3456', '5.0'])
          typedNumber(it),
      ],
      [3.5, 3.5, .25, .5, .5, -1.5, 1500, 1.5, 12.3456, 5],
    );
    for (final it in [
      '',
      '3,',
      ',',
      '1,500',
      '0,500',
      '1,2,3',
      '1,234.5',
      '1.234,5',
      '3 5',
      '0x10',
      'NaN',
      'Infinity',
      '9' * 400,
    ]) {
      expect(typedNumber(it), isNull, reason: it);
    }
  });

  test('a comma that may be for thousands is never guessed: what to type instead', () {
    expect(twoWaysSaid('1,500'), '“1,500” can be read two ways. Type 1500, or 1.5.');
    expect(twoWaysSaid(' 12,000 '), '“12,000” can be read two ways. Type 12000, or 12.');
    expect(twoWaysSaid('0,250'), "“0,250” can't be read for sure. Type 0.25.");
    expect([
      for (final it in ['3,5', '1,50', '1.500', '1500', '1,2345', 'a,500']) twoWaysSaid(it),
    ], everyElement(isNull));
  });
}
