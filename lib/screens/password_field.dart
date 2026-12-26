import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../lucide.dart';

/// Where a backup's password is typed, in an AutofillGroup. The keyboard doesn't correct, suggest or learn it. The phone's
/// password manager may keep it and fill it in. It's hidden, and then can't be copied, until its button is tapped, and
/// hidden again once the app is no longer in front.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.label,
    required this.controller,
    this.makesNew = false,
    this.help,
    this.readOnly = false,
    this.last = true,
    this.onDone,
  });
  final String label;
  final TextEditingController controller;

  /// Whether a password is made here, or one there is typed.
  final bool makesNew;

  /// Said under the field.
  final String? help;
  final bool readOnly;

  /// Whether no other field follows, for the keyboard's own button.
  final bool last;
  final VoidCallback? onDone;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  late final AppLifecycleListener _leaving;

  @override
  void initState() {
    super.initState();
    // As soon as it isn't in front: the app switcher shows it as it is, and a quick return comes before it's hidden
    _leaving = AppLifecycleListener(onInactive: () => setState(() => _hidden = true));
  }

  @override
  void dispose() {
    _leaving.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    readOnly: widget.readOnly,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    smartQuotesType: SmartQuotesType.disabled, // on by default while it's shown
    smartDashesType: SmartDashesType.disabled,
    autofillHints: [widget.makesNew ? AutofillHints.newPassword : AutofillHints.password],
    textInputAction: widget.last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: widget.onDone == null ? null : (_) => widget.onDone!(),
    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100), // so that the button is above the keyboard too
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.help,
      helperMaxLines: 20, // all of it, with large text too
      suffixIcon: IconButton(
        onPressed: () => setState(() => _hidden = !_hidden),
        icon: LucideIcon(_hidden ? Lucide.eye : Lucide.eyeOff),
        tooltip: _hidden ? 'Show what you typed' : 'Hide what you typed',
      ),
    ),
  );
}
