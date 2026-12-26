import 'package:material_ui/material_ui.dart';

import '../look.dart';
import 'page.dart';

/// Where there are no records: the first profile is made here, or a backup brought back.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.start, required this.useBackup});

  /// Makes the profile. Returns why the name wasn't taken; null when another screen takes this one's place.
  final Future<String?> Function(String name) start;
  final VoidCallback useBackup;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _name = TextEditingController();
  String? _refused; // why the name wasn't taken
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_saving) return; // a second tap, or Done on the keyboard, before the button is drawn as off
    setState(() {
      _saving = true;
      _refused = null;
    });
    final refused = await widget.start(_name.text);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _refused = refused;
    });
  }

  @override
  Widget build(BuildContext context) => StepPage(
    title: 'Welcome to Sanguity',
    hasBack: false,
    children: [
      const Text('Everything you add stays on this phone.'),
      const Text("If you lose the phone or remove the app, your records are gone unless you've saved a backup."),
      const Text("Sanguity helps you keep track. It doesn't replace your doctor."),
      const Heading('Who are these records for?', small: true),
      TextField(
        controller: _name,
        readOnly: _saving,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null, // not left out: that's a field the autofill service is told of
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _start(),
        scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100), // so that Start is above the keyboard too
        decoration: InputDecoration(
          labelText: 'Name',
          errorText: _refused,
          errorMaxLines: 20, // all of it, with large text too
        ),
      ),
      FilledButton(onPressed: _saving ? null : _start, child: const Text('Start')),
      // Over its button, so that it's read before the tap that brings one back, with large letters too. Nearer to it than to
      // Start, as it's nothing to someone new
      Padding(
        padding: const EdgeInsets.only(top: 24 - Look.gap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              'With a backup, schedules and reminders come back as they were when it was made.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            OutlinedButton(onPressed: _saving ? null : widget.useBackup, child: const Text('I have a backup')),
          ],
        ),
      ),
    ],
  );
}
