import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../engine/answer.dart';
import '../../look.dart';
import '../../more.dart' show isNameOf;
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../meds/form.dart' show isHere;
import '../page.dart';

/// Asks before somebody is removed with all that's theirs. The button waits for their name, and the engine judges it again.
class RemovePage extends StatefulWidget {
  const RemovePage({
    super.key,
    required this.profile,
    required this.name,
    required this.said,
    required this.backupSaid,
    required this.confirm,
    required this.remove,
    required this.say,
    required this.toBackups,
  });
  final Profile profile;

  /// Theirs as the engine has it by now, which is what's to be typed.
  final String name;

  /// The engine's words: what goes, when a backup was saved, and what the name is typed for.
  final String said, backupSaid, confirm;

  /// Ends once they're gone, and this page with them. Throws what the engine does.
  final Future<void> Function(String name) remove;

  /// Says it over whatever is there, once this page has gone.
  final void Function(String said) say;
  final VoidCallback toBackups;

  @override
  State<RemovePage> createState() => _RemovePageState();
}

class _RemovePageState extends State<RemovePage> {
  final _name = TextEditingController();
  bool _removing = false;
  Failure? _broken;

  bool get _isTheirs => isNameOf(widget.name, _name.text);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    if (_removing || !_isTheirs) return;
    setState(() {
      _removing = true;
      _broken = null;
    });
    final RemovePage(:say, profile: Profile(:name)) = widget;
    Failure? broken;
    try {
      await widget.remove(_name.text);
    } catch (error) {
      broken = Failure(error);
    }
    if (!isHere(this)) {
      // Taken away meanwhile, by a reminder that was tapped
      if (broken != null) say("$name wasn't removed. ${broken.said}");
      return;
    }
    setState(() {
      _removing = false;
      _broken = broken;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = 'Remove ${widget.profile.name}?', broken = _broken;
    return PopScope(
      canPop: !_removing, // what came of it is said here
      child: RecordPage(
        profile: widget.profile,
        title: title,
        child: PageBody(
          children: [
            Heading(title),
            Text(widget.said),
            Group(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Look.gap,
                children: [
                  Text(widget.backupSaid),
                  OutlinedButton(onPressed: _removing ? null : widget.toBackups, child: const Text('To Backups')),
                ],
              ),
            ),
            Text(widget.confirm),
            TextField(
              controller: _name,
              readOnly: _removing,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              autofillHints: null,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Name',
                // Else nothing says why the button waits
                helperText: 'Type it exactly as above, with capitals and accents.',
                helperMaxLines: 20,
                errorText: broken == null || broken.damaged ? null : broken.said,
                errorMaxLines: 20,
              ),
            ),
            FilledButton(
              style: takesAway(context),
              onPressed: _removing || !_isTheirs ? null : () => unawaited(_remove()),
              child: Text(_removing ? 'Removing…' : 'Remove'),
            ),
            if (broken != null && broken.damaged) Damaged(broken.said),
          ],
        ),
      ),
    );
  }
}
