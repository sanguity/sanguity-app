import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../engine/engine.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../phone/phone.dart';
import 'page.dart';
import 'password_field.dart';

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
    required this.home,
    this.changed,
    this.now = DateTime.now,
  });

  /// Open.
  final Engine engine;
  final Phone phone;
  final Lock lock;

  /// As in [Backup].
  final String folder, cache;

  /// Tells when there may be records that are in no backup.
  final Listenable? changed;

  /// Home, with the part about backups in its place.
  final Widget Function(Widget backup) home;

  /// The time of day, for whether a day is in this year.
  final DateTime Function() now;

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
          AtHome() => widget.home(_AtHome(_backup, widget.now(), turnOff: _turnOff)),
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
  const _AtHome(this.backup, this.today, {required this.turnOff});
  final Backup backup;
  final DateTime today;

  /// The password, once they're sure.
  final VoidCallback turnOff;

  @override
  Widget build(BuildContext context) {
    final status = backup.status, free = backup.isFree;
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Look.gap,
        children: [
          if (status != null) ...[
            Text(switch (status.saved) {
              null => 'Backup: none yet',
              final day => 'Backup: saved on ${_said(day, today)}',
            }, style: Theme.of(context).textTheme.titleMedium),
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
              "Saved on ${_said(day, today)}. Sanguity can't see whether the file is still there, so keep it somewhere "
              'safe.',
            ),
          if (status != null)
            Semantics(
              liveRegion: backup.openingIsNews, // else it would be read out each time Home shows
              child: Text(status.password ? onlyWithSaid : anyoneSaid),
            ),
          FilledButton(onPressed: free && !backup.stillSaving ? backup.make : null, child: const Text('Make a backup')),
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

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "23 December", with the year if it isn't this one.
String _said(DateTime day, DateTime today) =>
    '${day.day} ${_months[day.month - 1]}${day.year == today.year ? '' : ' ${day.year}'}';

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

Future<bool> _sureToTurnOff(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Turn off the password?'),
        content: const Text("New backups will open without it. Any you saved with it still need it."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Turn it off')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
        ],
      ),
    ) ??
    false;
