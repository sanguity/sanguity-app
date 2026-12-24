import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';

final _c = DynamicLibrary.process();
final _malloc = _c.lookupFunction<Pointer<Uint8> Function(Size), Pointer<Uint8> Function(int)>('malloc');
final _free = _c.lookupFunction<Void Function(Pointer<Uint8>), void Function(Pointer<Uint8>)>('free');
final _setenv = _c
    .lookupFunction<
      Int Function(Pointer<Uint8>, Pointer<Uint8>, Int),
      int Function(Pointer<Uint8>, Pointer<Uint8>, int)
    >('setenv');
final _unsetenv = _c.lookupFunction<Int Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('unsetenv');
final _tzset = _c.lookupFunction<Void Function(), void Function()>('tzset');

Pointer<Uint8> _text(String text) {
  final at = _malloc(text.length + 1);
  at.asTypedList(text.length + 1).setAll(0, [...text.codeUnits, 0]);
  return at;
}

/// The time zone of this process itself, as a phone's change of it is, until the test ends. The app's [DateTime]s go by it.
void setZone(String name) {
  void set(String? to) {
    final tz = _text('TZ');
    if (to == null) {
      _unsetenv(tz);
    } else {
      final value = _text(to);
      _setenv(tz, value, 1);
      _free(value);
    }
    _free(tz);
    _tzset();
  }

  set(name);
  addTearDown(() => set(null));
}
