import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Nobody can copy, cut or share, from the field's menu or with a screen reader's own actions: with controls of this older
/// kind Flutter builds the menu from them, and leaves out what they can't do. It doesn't ask a contextMenuBuilder then.
class _Menu extends MaterialTextSelectionControls {
  @override
  bool canCopy(TextSelectionDelegate delegate) => false;

  @override
  bool canCut(TextSelectionDelegate delegate) => false;
}

/// For a screen reader's Paste the field calls [handlePaste] and then pastes by itself, so here that does nothing: the words
/// would be there twice. The menu's Paste is only [handlePaste], so the menu is a [_Menu]'s.
class _NoCopying extends _Menu {
  @override
  Future<void> handlePaste(TextSelectionDelegate delegate) async {}

  @override
  Widget buildToolbar(
    BuildContext context,
    Rect globalEditableRegion,
    double textLineHeight,
    Offset selectionMidpoint,
    List<TextSelectionPoint> endpoints,
    TextSelectionDelegate delegate,
    ValueListenable<ClipboardStatus>? clipboardStatus,
    Offset? lastSecondaryTapDownPosition,
  ) =>
      // ignore: deprecated_member_use, the one way that also takes a screen reader's Copy and Cut away
      _Menu().buildToolbar(
        context,
        globalEditableRegion,
        textLineHeight,
        selectionMidpoint,
        endpoints,
        delegate,
        clipboardStatus,
        lastSecondaryTapDownPosition,
      );
}

final _noCopying = _NoCopying();

/// Where words of the recovery phrase are typed. The keyboard doesn't correct, suggest or learn them, the phone doesn't
/// offer to fill them in or to keep them, and they can be pasted but not copied, shared or looked up from here.
class WordsField extends StatelessWidget {
  const WordsField({
    super.key,
    required this.label,
    required this.controller,
    this.readOnly = false,
    this.maxLines = 1,
    this.last = true,
    this.onDone,
  });
  final String label;
  final TextEditingController controller;
  final bool readOnly;
  final int maxLines;

  /// Whether another field follows, for the keyboard's own button; only with one line.
  final bool last;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {CopySelectionTextIntent: DoNothingAction()}, // a real keyboard's Ctrl+C and Ctrl+X
    child: TextField(
      controller: controller,
      readOnly: readOnly,
      minLines: 1,
      maxLines: maxLines,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null, // not left out: that's a field the autofill service is told of
      textInputAction: maxLines > 1 ? null : (last ? TextInputAction.done : TextInputAction.next),
      onSubmitted: onDone == null ? null : (_) => onDone!(),
      selectionControls: _noCopying,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}
