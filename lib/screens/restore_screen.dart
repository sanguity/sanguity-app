import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import '../engine/engine.dart';
import '../lock/lock.dart';
import '../phone/phone.dart';
import 'frame.dart' show OpenPages;
import 'page.dart';
import 'password_field.dart';

/// What there is to do after a try that brought nothing back.
enum _Next {
  /// Type the password. The file is still in its place, as it is for [again].
  password,
  again,
  file,
  anotherFile,
}

/// Said before the person agrees to bring a backup back, as a dose stopped since is reminded of again. The welcome screen has
/// words of its own, for someone who may have no backup.
const schedulesComeBackSaid = 'Schedules and their reminders come back as they were when the backup was made.';

/// Brings a backup back: it has the file picked at once, and brings it back as soon as it's there. Only a backup with a
/// password asks for anything more.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({
    super.key,
    required this.pickFile,
    required this.useBackup,
    required this.lock,
    required this.drop,
    this.replaces = false,
  });

  /// Has the file picked and copied to where the engine takes it from. False is cancelled.
  final Future<bool> Function() pickFile;

  /// Throws if there's something to do about it here. Once it returns, the screen under this one shows what came of it.
  /// Whether the backup was opened, so that the password was the right one.
  final Future<bool> Function(String? password) useBackup;
  final Lock lock;

  /// Deletes the app's copy of the file, unless the engine may still be reading it. One without a password holds all that's
  /// in it and its keys, so it isn't kept behind the lock, nor once this page has gone, however it goes.
  final VoidCallback drop;

  /// Whether the backup is to take the place of what's on this phone.
  final bool replaces;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  /// How often to ask again while the engine is busy, a second apart.
  static const _tries = 60;

  final _password = TextEditingController();
  _Next? _next; // null until the first try has ended
  bool _busy = false, _bringing = false;
  bool _asked = false; // this file's password was asked for
  String? _said; // what went wrong

  @override
  void initState() {
    super.initState();
    widget.lock.addListener(_locks);
    _pick();
  }

  /// A file with a password stays: they may have left to fetch that.
  void _locks() {
    if (widget.lock.state != LockState.locked || _busy || _next != _Next.again) return;
    widget.drop();
    setState(() => _next = _Next.file);
  }

  @override
  void dispose() {
    widget.lock.removeListener(_locks);
    widget.drop();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    final bool picked;
    try {
      picked = await widget.pickFile();
    } on PhoneFailed catch (e) {
      return _stop(e.said, _Next.anotherFile);
    }
    if (!mounted) return;
    if (picked) {
      _asked = false;
      return _bring();
    }
    if (_next == null) return _leave();
    setState(() => _busy = false); // as it was before
  }

  /// With the file in its place: at once, once more, or with the password typed.
  void _use() {
    if (!_busy) _bring();
  }

  Future<void> _bring() async {
    setState(() {
      _busy = _bringing = true;
      _said = null;
    });
    final bool opened;
    try {
      opened = await _useBackup(_asked ? _password.text : null);
    } on PhoneFailed catch (e) {
      return _stop(e.said, _Next.file); // the engine deletes the file once it has brought it back, kept or not
    } on EngineRefused catch (e) {
      final first = !_asked; // then nothing was typed that could be wrong
      if (e.why == 'password') _asked = true;
      return _stop(e.why == 'password' && first ? null : e.said, switch (e.why) {
        'password' => _Next.password,
        'busy' => _Next.again,
        'file' || 'newer' => _Next.anotherFile,
        _ => e.status == 507 ? _Next.again : _Next.file,
      });
    }
    if (!mounted) return;
    // A password manager may keep one that opened the backup, and nothing else that was typed
    if (_asked) TextInput.finishAutofillContext(shouldSave: opened);
    _leave();
  }

  /// Unless the app has closed this page meanwhile: it may still be going off the screen.
  void _leave() {
    if (ModalRoute.of(context) case final page? when page.isActive) OpenPages.close(Navigator.of(context), page);
  }

  void _stop(String? said, _Next next) {
    if (!mounted) return;
    setState(() {
      _busy = _bringing = false;
      _said = said;
      _next = next;
    });
  }

  /// The engine may still be opening, or stopping: that's no error, so it's asked again.
  Future<bool> _useBackup(String? password) async {
    for (var tries = 1; ; tries++) {
      try {
        return await widget.useBackup(password);
      } on EngineRefused catch (e) {
        if (e.why != 'busy' || tries >= _tries || !mounted) rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_busy, child: _next == _Next.password ? _passwordPage() : _filePage());

  VoidCallback? get _back => _busy ? null : () => Navigator.pop(context);

  Widget _filePage() {
    if (_bringing) return const StepPage(title: _bringingSaid, live: true, hasBack: false, children: []);
    return StepPage(
      title: 'Bring back a backup',
      back: _back,
      children: [
        // Back would be no way out of a copy that stalls: Android still counts the file as being picked, and takes no other
        if (_busy)
          const Said("Waiting for the file… If it doesn't come, close Sanguity and open it again.")
        else ...[
          if (_said case final said?) Said(said),
          if (_said != null && widget.replaces) const Text(_asItWasSaid),
          FilledButton(
            onPressed: _next == _Next.again ? _use : _pick,
            child: Text(switch (_next) {
              _Next.again => 'Try again',
              _Next.anotherFile => 'Choose another file',
              _ => 'Choose the file',
            }),
          ),
        ],
      ],
    );
  }

  Widget _passwordPage() => StepPage(
    key: const ValueKey(_Next.password), // another page to a screen reader than the one before
    title: 'This backup has a password',
    back: _back,
    children: [
      AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel, // unless it opened the backup
        child: PasswordField(label: 'Password', controller: _password, readOnly: _busy, onDone: _use),
      ),
      if (_said case final said?) Said(said),
      if (_said != null && widget.replaces && !_bringing) const Text(_asItWasSaid),
      if (_bringing) const Said(_bringingSaid),
      FilledButton(onPressed: _busy ? null : _use, child: const Text('Open the backup')),
    ],
  );
}

const _asItWasSaid = "What's on this phone is as it was.";
const _bringingSaid = 'Bringing back your records…';
