import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../engine/engine.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../phone/phone.dart';
import '../when.dart';
import 'page.dart';
import 'password_field.dart';
import 'question.dart';

/// Home with its part about backups, and in its place the screens on the way to one. They aren't pages over it, so that none
/// is left behind when the password has to go.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.engine,
    required this.phone,
    required this.lock,
    required this.folder,
    required this.cache,
    required this.bringBack,
    required this.home,
    this.changed,
  });

  /// Open.
  final Engine engine;
  final Phone phone;
  final Lock lock;

  /// As in [Backup].
  final String folder, cache;

  /// Tells when there may be records that are in no backup.
  final Listenable? changed;

  /// To the page about a backup in the place of what's here.
  final VoidCallback bringBack;

  /// Home, with the part about backups in its place.
  final Widget Function(Widget backup) home;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late final _backup = Backup(widget.engine, widget.phone, widget.lock, folder: widget.folder, cache: widget.cache);

  @override
  void initState() {
    super.initState();
    _backup.load();
    widget.changed?.addListener(_look);
  }

  @override
  void dispose() {
    widget.changed?.removeListener(_look);
    _backup.dispose();
    super.dispose();
  }

  void _look() => unawaited(_backup.look());

  bool _asking = false;

  /// The password's switch, turned off: asks first.
  Future<void> _turnOff() async {
    if (_asking) return; // a second tap, before the question is there
    _asking = true;
    final sure = await _sureToTurnOff(context);
    _asking = false;
    if (sure && mounted) await _backup.dropPassword();
  }

  Future<void> _make() => _backup.make(
    saveAnyway: (said) async =>
        mounted &&
        await Question.ask(
          context,
          title: "This backup isn't complete",
          about: [said],
          does: 'Save it anyway',
          isLate: true, // it comes by itself, after a wait
        ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _backup,
    builder: (context, _) {
      final step = _backup.step;
      return PopScope(
        canPop: step is AtHome,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && step is! AtHome) _backup.back(); // at Home the frame has its own Back
        },
        child: switch (step) {
          AtHome() => widget.home(_AtHome(_backup, make: _make, turnOff: _turnOff, bringBack: widget.bringBack)),
          ShowsPassword(:final password) => StepPage(
            key: ObjectKey(step),
            title: 'Your password',
            back: _backup.back,
            children: [
              Text(password, style: Theme.of(context).textTheme.titleLarge),
              OutlinedButton(onPressed: _backup.changePassword, child: const Text('Change it')),
            ],
          ),
          SetsPassword(:final another) => _NewPassword(_backup, another: another, key: ObjectKey(step)),
          Making(:final canStop) => StepPage(
            title: 'Making your backup…',
            live: true,
            hasBack: false,
            children: [if (canStop) OutlinedButton(onPressed: _backup.stopWaiting, child: const Text('Stop waiting'))],
          ),
        },
      );
    },
  );
}

class _AtHome extends StatelessWidget {
  const _AtHome(this.backup, {required this.make, required this.turnOff, required this.bringBack});
  final Backup backup;
  final VoidCallback make;

  /// The password, once they're sure.
  final VoidCallback turnOff, bringBack;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      _makes(context),
      Group(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Look.gap,
          children: [
            const Text("If you have a backup already: bringing it back replaces everything on this phone."),
            OutlinedButton(onPressed: backup.isFree ? bringBack : null, child: const RoomyWords(bringBackSaid)),
          ],
        ),
      ),
    ],
  );

  Widget _makes(BuildContext context) {
    final status = backup.status, free = backup.isFree;
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [
          if (status != null) ...[
            Text(switch (status.saved) {
              null => 'Backup: none yet',
              final day => 'Backup: saved on ${When.onDay(day).said(context)}',
            }, style: Theme.of(context).textTheme.titleMedium),
            if (status.lacks case final lacks?) Note(lacks),
            if (status.asks)
              Text(
                status.saved == null
                    ? "You have records that aren't in any backup."
                    : 'There are new records since your last backup.',
              ),
          ],
          if (backup.unfinished) const Said(unfinishedSaid),
          if (backup.stillSaving) const Said(stillSavingSaid),
          if (backup.said case final said?) Said(said),
          if (backup.justSaved case final day?)
            Said(
              // (who can open it is said right under this)
              "Saved on ${When.onDay(day).said(context)}. If it's only on this phone, it's lost if the phone is: keep a copy "
              "somewhere else too. Sanguity can't see whether the file is still there.",
            ),
          if (status != null)
            Semantics(
              liveRegion: backup.openingIsNews, // else it would be read out each time Home shows
              child: Text(status.password ? onlyWithSaid : anyoneSaid),
            ),
          if (backup.justSaved == null) // (else it's said above, of the one just saved)
            const Text("If you lose this phone or remove the app, your records are gone unless you've saved a backup."),
          const Text('One file with the records of everyone on this phone.'),
          FilledButton(onPressed: free && !backup.stillSaving ? make : null, child: const Text('Make a backup')),
          if (status != null)
            SwitchListTile(
              value: status.password,
              onChanged: free ? (on) => on ? backup.addPassword() : turnOff() : null,
              title: const Text('Add a password'),
              subtitle: status.password ? null : const Text('Off by default. New backups then open only with it.'),
              contentPadding: EdgeInsets.zero,
            ),
          if (status?.password ?? false)
            OutlinedButton(onPressed: free ? backup.showPassword : null, child: const Text('Show my password')),
        ],
      ),
    );
  }
}

/// Where the password is typed, twice: the first, or another one. What's typed is only in its fields.
class _NewPassword extends StatefulWidget {
  const _NewPassword(this.backup, {super.key, required this.another});
  final Backup backup;
  final bool another;

  @override
  State<_NewPassword> createState() => _NewPasswordState();
}

class _NewPasswordState extends State<_NewPassword> {
  final _one = TextEditingController(), _two = TextEditingController();

  @override
  void dispose() {
    _one.dispose();
    _two.dispose();
    super.dispose();
  }

  void _save() => widget.backup.savePassword(
    _one.text,
    _two.text,
    taken: TextInput.finishAutofillContext, // a password manager may keep it
  );

  @override
  Widget build(BuildContext context) {
    final backup = widget.backup, free = backup.isFree;
    return StepPage(
      title: widget.another ? 'Change your password' : 'Add a password',
      back: free ? backup.back : null,
      children: [
        const Text(
          "You'll type it to open a backup on another phone. It can't be reset: if you forget it and lose this phone, "
          'nobody can open the backup.',
        ),
        if (backup.status?.saved != null)
          const Text(
            // Some may have a password and some none, or another one, and the app doesn't know which
            "Backups you've already saved don't change: each still opens the way it did when you saved it.",
          ),
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel, // unless it was saved
          child: Column(
            spacing: Look.gap,
            children: [
              PasswordField(
                label: 'Password',
                controller: _one,
                makesNew: true,
                help: 'At least 12 characters',
                readOnly: !free,
                last: false,
              ),
              PasswordField(label: 'The same again', controller: _two, makesNew: true, readOnly: !free, onDone: _save),
            ],
          ),
        ),
        if (backup.said case final said?) Said(said),
        FilledButton(onPressed: free ? _save : null, child: const Text('Save')),
      ],
    );
  }
}

Future<bool> _sureToTurnOff(BuildContext context) => Question.ask(
  context,
  title: 'Turn off the password?',
  about: const ['New backups will open without it. Any you saved with it still need it.'],
  does: 'Turn it off',
  loses: true,
);
