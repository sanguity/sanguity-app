import 'package:material_ui/material_ui.dart';

import '../engine/engine.dart';

/// What the app opens on: the names of the profiles kept on this phone, or, when there's none, the making of the first.
class FirstScreen extends StatefulWidget {
  const FirstScreen({super.key, required this.engine, required this.open, required this.openAgain});
  final Engine engine;

  /// Opens the records. Called once; it throws as the engine does.
  final Future<void> Function() open;

  /// Puts a new engine, and a new screen, in the place of these.
  final VoidCallback openAgain;

  @override
  State<FirstScreen> createState() => _FirstScreenState();
}

class _FirstScreenState extends State<FirstScreen> {
  final _name = TextEditingController();
  List<String>? _profiles; // null until the engine has said
  String? _broke; // why there's nothing to show
  String? _refused; // why the name wasn't taken
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load(widget.open);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Shows the profiles there are, once [first] is done.
  Future<void> _load([Future<void> Function()? first]) async {
    List<String>? profiles;
    String? broke;
    try {
      await first?.call();
      final me = await widget.engine.get('/api/me');
      profiles = [for (final profile in (me as Map)['profiles'] as List) (profile as Map)['name'] as String];
    } on EngineFailed catch (e) {
      broke = e.said;
    } on EngineRefused catch (e) {
      broke = e.said;
    } on TypeError {
      broke = brokeSaid; // not an answer this screen knows
    }
    if (!mounted) return;
    setState(() {
      _profiles = profiles;
      _broke = broke;
    });
  }

  Future<void> _start() async {
    if (_saving) return; // a second tap, or Done on the keyboard, before the button is drawn as off
    setState(() {
      _saving = true;
      _refused = null;
    });
    String? refused;
    try {
      await widget.engine.post('/api/profiles', {'name': _name.text});
      await _load();
    } on EngineFailed catch (e) {
      refused = e.said;
    } on EngineRefused catch (e) {
      refused = e.said;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _refused = refused;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: _shown()),
        ),
      ),
    ),
  );

  List<Widget> _shown() => switch ((_broke, _profiles)) {
    (final broke?, _) => [
      _heading("Sanguity couldn't open"),
      Text(broke),
      FilledButton(onPressed: widget.openAgain, child: const Text('Try again')),
    ],
    (_, null) => [const Text('Opening your records…'), const CircularProgressIndicator()],
    (_, []) => [
      _heading('Who are these records for?'),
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
        decoration: InputDecoration(
          labelText: 'Name',
          border: const OutlineInputBorder(),
          errorText: _refused,
          errorMaxLines: 20, // all of it, with large text too
        ),
      ),
      FilledButton(onPressed: _saving ? null : _start, child: const Text('Start')),
    ],
    (_, final names?) => [_heading('Records kept on this phone'), for (final name in names) Text(name)],
  };

  Widget _heading(String text) =>
      Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.headlineSmall));
}
