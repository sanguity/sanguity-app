import 'package:material_ui/material_ui.dart';

/// Nobody can copy or cut, from the field's menu or with a screen reader's own actions.
class _NoCopying extends MaterialTextSelectionControls {
  @override
  bool canCopy(TextSelectionDelegate delegate) => false;

  @override
  bool canCut(TextSelectionDelegate delegate) => false;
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
      contextMenuBuilder: (context, field) => AdaptiveTextSelectionToolbar.buttonItems(
        anchors: field.contextMenuAnchors,
        buttonItems: [
          for (final item in field.contextMenuButtonItems)
            if (item.type == ContextMenuButtonType.paste || item.type == ContextMenuButtonType.selectAll) item,
        ],
      ),
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}
