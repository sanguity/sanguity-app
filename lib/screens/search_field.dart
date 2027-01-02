import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../lucide.dart';

/// How long nothing is typed before it's searched for.
const searchPause = Duration(milliseconds: 300);

/// Where a person types what they look for among their records. It stays here: the keyboard learns nothing from it.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.words,
    this.label = 'Search',
    this.focus,
    this.opensKeyboard = false,
    required this.typed,
    this.end,
    this.endSaid = 'Close search',
  });
  final TextEditingController words;

  /// What can be typed.
  final String label;
  final FocusNode? focus;
  final bool opensKeyboard;
  final ValueChanged<String> typed;

  /// The button at its end; null: there's none.
  final VoidCallback? end;
  final String endSaid;

  @override
  Widget build(BuildContext context) => TextField(
    controller: words,
    focusNode: focus,
    autofocus: opensKeyboard,
    onChanged: typed,
    textInputAction: TextInputAction.search,
    maxLength: 200, // the engine takes no more
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: null,
    decoration: InputDecoration(
      labelText: label,
      counterText: '',
      suffixIcon: end == null ? null : IconButton(onPressed: end, tooltip: endSaid, icon: const LucideIcon(Lucide.x)),
    ),
  );
}
