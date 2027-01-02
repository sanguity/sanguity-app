import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../doses.dart' show justNow;
import '../../engine/answer.dart';
import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../may_save.dart';
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../page.dart';
import '../question.dart';
import 'add_sheet.dart';

/// Whose records files are that another app sent.
sealed class Answer {}

class Someone extends Answer {
  Someone(this.profile);
  final Profile profile;
}

class SomeoneNew extends Answer {}

/// They aren't to be added.
class Nobody extends Answer {}

/// Asks for each lot, and none is chosen beforehand: the wrong person's records are hard to take apart again. It ends with
/// the [Answer], or null when it's put off.
///
/// It comes by itself, over whatever the person is at: so for a moment it takes no tap, as that was meant for something else.
class WhoseSheet extends StatefulWidget {
  const WhoseSheet({super.key, required this.profiles, required this.names, required this.picked});
  final List<Profile> profiles;

  /// The files'.
  final List<String> names;

  /// By the person, before the app was stopped; else another app sent them.
  final bool picked;

  @override
  State<WhoseSheet> createState() => _WhoseSheetState();
}

class _WhoseSheetState extends State<WhoseSheet> {
  static const _most = 5;
  bool _takes = false;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    _soon = Timer(justNow, () => setState(() => _takes = true));
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void say(Answer answer) => Navigator.pop(context, answer);
    final WhoseSheet(:profiles, :names, :picked) = widget;
    final only = profiles.length == 1 ? profiles.single : null;
    final sheet = SheetBody(
      only == null ? 'Whose records are these?' : "Add to ${only.name}'s records?",
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(picked ? 'You picked:' : 'Sent by another app:', style: Theme.of(context).textTheme.bodySmall),
              for (final name in names.take(_most)) Text(name),
              if (names.length > _most) Text('and ${names.length - _most} more'),
            ],
          ),
        ),
        if (only != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 0),
            child: FilledButton(onPressed: () => say(Someone(only)), child: const Text('Add')),
          ),
          const SizedBox(height: 8),
        ] else
          for (final profile in profiles)
            ListTile(leading: Avatar(profile), title: Text(profile.name), onTap: () => say(Someone(profile))),
        ListTile(
          leading: const SizedBox(
            width: Look.avatar,
            child: Center(child: LucideIcon(Lucide.plus)),
          ),
          title: Text(only == null ? 'Someone new' : 'For someone new'),
          onTap: () => say(SomeoneNew()),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 0),
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
            onPressed: () => say(Nobody()),
            child: const Text("Don't add"),
          ),
        ),
      ],
    );
    return AbsorbPointer(absorbing: !_takes, child: sheet);
  }
}

/// Asks for a name, and stays until there's a profile with it or the person thinks better of it.
class SomeoneNewDialog extends StatefulWidget {
  const SomeoneNewDialog({super.key, this.title, this.refused, required this.add});

  /// null: they're for files that wait.
  final String? title;

  /// Why another name wasn't taken, said from the beginning.
  final String? refused;

  /// null: something else goes on just now. Throws what the engine does.
  final Future<Profile?> Function(String name) add;

  @override
  State<SomeoneNewDialog> createState() => _SomeoneNewDialogState();
}

class _SomeoneNewDialogState extends State<SomeoneNewDialog> {
  final _name = TextEditingController();
  late String? _refused = widget.refused;
  bool _saving = false;
  final _mayBe = MaySave();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _holds(bool it) => OpenPages.holdsUnsaved(context, 'name', it, mayBeSaved: () => _mayBe.holds);

  Future<void> _add() async {
    if (_saving) return;
    final name = _name.text;
    if (_mayBe.isAnother(name)) {
      final adds = await Question.ask(
        context,
        title: 'Add another person?',
        about: ['The first one may be added. Look at who is here before you add another, or there may be two.'],
        does: 'Add another',
        isLate: true, // a second tap on Add isn't a yes to it
      );
      if (!adds || !mounted) return;
    }
    setState(() {
      _saving = true;
      _refused = null;
    });
    _mayBe.sends();
    String? refused;
    try {
      if (await widget.add(name) == null) refused = "That didn't work just now. Try again.";
      _mayBe.ends();
    } catch (error) {
      final failure = Failure(error);
      refused = failure.said;
      _mayBe.ended(name, failure);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _refused = refused;
    });
    final route = ModalRoute.of(context);
    if (refused != null || route == null || !route.isActive) return;
    _holds(false);
    OpenPages.close(Navigator.of(context), route);
  }

  @override
  // The newest first: with large letters and the keyboard there's no room for both
  Widget build(BuildContext context) => _question({?_refused, ?_mayBe.said});

  Widget _question(Set<String> all) => Question(
    title: widget.title ?? 'Who are these records for?',
    about: TextField(
      controller: _name,
      readOnly: _saving,
      autofocus: true,
      textCapitalization: TextCapitalization.words,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null, // not left out: that's a field the autofill service is told of
      textInputAction: TextInputAction.done,
      onChanged: (name) => _holds(name.isNotEmpty),
      onSubmitted: (_) => unawaited(_add()),
      decoration: InputDecoration(labelText: 'Name', error: all.isEmpty ? null : Wrong(all.join('\n'))),
    ),
    does: 'Add',
    yes: _saving ? null : _add,
    no: _saving ? null : () => unawaited(Navigator.maybePop(context)),
  );
}
