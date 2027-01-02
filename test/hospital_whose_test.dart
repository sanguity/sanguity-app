import 'package:flutter_test/flutter_test.dart';
import 'package:sanguity_app/hospital/whose.dart';

void main() {
  final day = DateTime(2015, 3, 3);

  test('what a hospital calls somebody or itself is one short line, whatever it sent', () {
    expect(oneLine('  Willowbrook\n\tHealth\u202e \u0000 '), 'Willowbrook Health');
    expect(oneLine('\u200f\n'), '');
    final long = oneLine('Hospital ' * 60);
    expect([long.length <= 120, long.endsWith('…'), oneLine('a' * 120)], [true, true, 'a' * 120]);
    expect(oneLine('${'a' * 118}😀😀'), '${'a' * 118}…', reason: 'no half of a letter');
  });

  test('the first name is what somebody is greeted by', () {
    for (final (all, first) in [
      ('Maya Fairweather', 'Maya'),
      ('Camila Maria Lopez', 'Camila'),
      ('Lopez, Camila Maria', 'Camila'),
      ('Dr. Ada Hill', 'Ada'),
      ('Cher', 'Cher'),
      ('M.', 'M.'),
      ('Lopez,', 'Lopez'),
      (' , ', ''),
      ('', ''),
    ]) {
      expect(firstNameOf(all), first, reason: all);
    }
  });

  test('maybe the same person: the same birth date, and the name here is theirs at the hospital', () {
    bool same(String here, DateTime? born, String there, DateTime? bornThere) =>
        maybeSamePerson(name: here, born: born, atHospital: there, bornAtHospital: bornThere);
    for (final name in ['Maya', 'maya fairweather', 'Maya  Fairweather', 'Maya Rose Fairweather']) {
      expect(same(name, day, 'Maya Rose Fairweather', day), isTrue, reason: name);
    }
    expect(same('Maya', day, 'FAIRWEATHER, MAYA', day), isTrue);
    for (final (name, why) in [
      ('Ben', 'a twin'),
      ('Fairweather', 'only what the whole family is called'),
      ('Rose', 'not what they go by'),
      ('Maya Hill', 'another of that first name'),
      ('Mum', 'nobody can tell'),
      ('', 'no name'),
    ]) {
      expect(same(name, day, 'Maya Rose Fairweather', day), isFalse, reason: why);
    }
    expect(same('Maya', day, 'Maya Fairweather', DateTime(2015, 3, 4)), isFalse, reason: 'another day');
    expect(same('Maya', null, 'Maya Fairweather', day), isFalse, reason: 'none here');
    expect(same('Maya', day, 'Maya Fairweather', null), isFalse, reason: 'none there');
    expect(same('Maya', null, 'Maya Fairweather', null), isFalse, reason: 'two of one name, and no birth date');
    expect(same('', day, '', day), isFalse, reason: 'no name at all');
  });

  test('one whole name: the same words, whatever their order, case and commas', () {
    for (final other in ['Lopez, Maria Jose', 'maria  jose LOPEZ', 'Jose Maria Lopez\n']) {
      expect(isSameName('Maria Jose Lopez', other), isTrue, reason: other);
    }
    for (final other in [
      'Maria',
      'Maria Lopez',
      'Maria Fernanda Lopez',
      'Maria Jose Lopez Lopez',
      'M. Jose Lopez',
      '',
    ]) {
      expect(isSameName('Maria Jose Lopez', other), isFalse, reason: other);
    }
    expect(isSameName('', ' , '), isFalse);
  });
}
