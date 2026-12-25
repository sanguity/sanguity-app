import 'package:flutter/widgets.dart';

import '../engine/as_written.dart';

/// What's in a field that starts with a text of the records, or is given one. It's shown [asWritten]; as long as nobody has
/// changed it, what's sent is the text as it came.
class CameField extends TextEditingController {
  CameField([this._came = '']) : super(text: asWritten(_came));
  String _came;

  /// Puts another one there.
  void put(String came) {
    _came = came;
    text = asWritten(came);
  }

  String get sends => text == asWritten(_came) ? _came : text;
}
