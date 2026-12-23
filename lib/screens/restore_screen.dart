import 'package:material_ui/material_ui.dart';

import '../engine/engine.dart';
import '../phone/phone.dart';
import 'page.dart';
import 'words_field.dart';

/// Brings a backup back: the file, then its ten words.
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
  /// How often to ask again while the engine is busy, a second apart.
  static const _tries = 60;

  final _words = TextEditingController();
  bool _picked = false, _busy = false, _bringing = false;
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
    setState(() => _bringing = true);
    try {
      await _useBackup(_words.text);
    } finally {
      _bringing = false;
    }
    if (mounted) Navigator.pop(context);
  });

  /// The engine may still be opening, or stopping: that's no error, so it's asked again.
  Future<void> _useBackup(String words) async {
    for (var tries = 1; ; tries++) {
      try {
        return await widget.useBackup(words);
      } on EngineRefused catch (e) {
        if (e.why != 'busy' || tries >= _tries || !mounted) rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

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
          WordsField(label: 'Recovery phrase', controller: _words, readOnly: _busy, maxLines: 5),
          FilledButton(onPressed: _busy ? null : _bring, child: const Text('Bring them back')),
        ],
        // Back would be no way out of a copy that stalls: Android still counts the file as being picked, and takes no other
        if (_busy)
          Semantics(
            liveRegion: true,
            child: Text(
              _bringing
                  ? 'Bringing back your records…'
                  : "Waiting for the file… If it doesn't come, close Sanguity and open it again.",
            ),
          ),
      ],
    ),
  );
}
