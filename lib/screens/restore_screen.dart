import 'package:material_ui/material_ui.dart';

import '../engine/engine.dart';
import '../phone/phone.dart';
import 'page.dart';

/// Brings a backup back: the file, then its ten words. The plainest that works.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key, required this.pickFile, required this.useBackup});

  /// Has the file picked and copied to where the engine takes it from. False is cancelled.
  final Future<bool> Function() pickFile;

  /// Throws if the backup wasn't brought back. Once it returns, the screen under this one shows what came of it.
  final Future<void> Function(String words) useBackup;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _words = TextEditingController();
  bool _picked = false, _busy = false;
  String? _said; // what went wrong

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() what) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _said = null;
    });
    String? said;
    try {
      await what();
    } on PhoneFailed catch (e) {
      said = e.said;
      _picked = false; // the engine deletes the file once it has brought it back, kept or not
    } on EngineRefused catch (e) {
      said = e.said;
      _picked = e.why == 'words' || e.why == 'busy' || e.status == 507; // else it takes another file
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = said;
    });
  }

  Future<void> _pick() => _do(() async {
    if (await widget.pickFile()) _picked = true;
  });

  Future<void> _bring() => _do(() async {
    await widget.useBackup(_words.text);
    if (mounted) Navigator.pop(context);
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: PlainPage(
      bar: AppBar(),
      children: [
        const Heading('Bring back your records'),
        const Text('Choose your backup file, then type your ten words.'),
        if (_said case final said?) Semantics(liveRegion: true, child: Text(said)),
        OutlinedButton(onPressed: _busy ? null : _pick, child: const Text('Choose the file')),
        if (_picked) ...[
          TextField(
            controller: _words,
            readOnly: _busy,
            minLines: 1,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null, // not left out: that's a field the autofill service is told of
            decoration: const InputDecoration(labelText: 'Recovery phrase', border: OutlineInputBorder()),
          ),
          FilledButton(onPressed: _busy ? null : _bring, child: const Text('Bring them back')),
        ],
        if (_picked && _busy) const Text('Bringing back your records…'),
      ],
    ),
  );
}
