import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../engine/engine.dart';
import '../lock/lock.dart';
import '../phone/phone.dart';
import 'page.dart';
import 'words_field.dart';

/// Home with its part about backups, and in its place the screens on the way to one. They aren't pages over it, so that none
/// is left behind when the words have to go.
class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.engine,
    required this.phone,
    required this.lock,
    required this.folder,
    required this.cache,
    required this.home,
    this.now = DateTime.now,
  });

  /// Open.
  final Engine engine;
  final Phone phone;
  final Lock lock;

  /// As in [Backup].
  final String folder, cache;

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
  }

  @override
  void dispose() {
    _backup.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _backup,
    builder: (context, _) {
      final step = _backup.step;
      return PopScope(
        canPop: step is AtHome,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _backup.back();
        },
        child: switch (step) {
          AtHome() => widget.home(_AtHome(_backup, widget.now())),
          ShowsPhrase() => _Phrase(_backup, step, key: ObjectKey(step)),
          AsksWords() => _TwoWords(_backup, step, key: ObjectKey(step)),
          Making(:final canStop) => _Page(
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

/// Named as a page is, so a screen reader says it when it comes.
class _Page extends StatelessWidget {
  const _Page({required this.title, this.live = false, this.hasBack = true, this.back, required this.children});
  final String title;

  /// Whether it's news, to be read out as it comes.
  final bool live;

  /// Whether there's a way back: an iPhone has no Back of its own.
  final bool hasBack;

  /// null: not just now.
  final VoidCallback? back;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: true,
    namesRoute: true,
    explicitChildNodes: true,
    label: title,
    child: PlainPage(
      bar: hasBack
          ? AppBar(
              // Not a BackButton: without onPressed that goes back by itself
              leading: IconButton(
                onPressed: back,
                icon: const BackButtonIcon(),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              ),
            )
          : null,
      children: [
        Semantics(liveRegion: live, child: Heading(title)),
        ...children,
      ],
    ),
  );
}

class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Text(text));
}

class _AtHome extends StatelessWidget {
  const _AtHome(this.backup, this.today);
  final Backup backup;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final status = backup.status, free = backup.isFree;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        if (status != null) ...[
          Text(switch (status.saved) {
            null => 'Backup: none yet',
            final day => 'Backup: saved on ${_said(day, today)}',
          }),
          if (status.asks)
            Text(
              status.saved == null
                  ? "You have records that aren't in any backup."
                  : 'There are new records since your last backup.',
            ),
        ],
        if (backup.unfinished) const _Said(unfinishedSaid),
        if (backup.stillSaving) const _Said(stillSavingSaid),
        if (backup.said case final said?) _Said(said),
        if (backup.justSaved case final day?)
          _Said(
            "Saved on ${_said(day, today)}. Sanguity can't see whether the file is still there, so keep it somewhere "
            'safe.',
          ),
        FilledButton(onPressed: free && !backup.stillSaving ? backup.make : null, child: const Text('Make a backup')),
        if (status?.phrase ?? false)
          OutlinedButton(onPressed: free ? backup.showPhrase : null, child: const Text('Show my recovery phrase')),
      ],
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

class _Phrase extends StatelessWidget {
  const _Phrase(this.backup, this.phrase, {super.key});
  final Backup backup;
  final ShowsPhrase phrase;

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Your recovery phrase',
    back: backup.back,
    children: [
      if (phrase.said case final said?) Text(said),
      const Text(
        'These ten words are the only way to open your backups. Write them down and keep them away from this phone. '
        'Nobody can open a backup without them, not even the people who make Sanguity.',
      ),
      for (final (i, word) in phrase.words.indexed)
        Text('${i + 1}. $word', style: Theme.of(context).textTheme.titleMedium),
      if (phrase.positions != null)
        FilledButton(onPressed: backup.written, child: const Text("I've written them down")),
    ],
  );
}

class _TwoWords extends StatefulWidget {
  const _TwoWords(this.backup, this.asked, {super.key});
  final Backup backup;
  final AsksWords asked;

  @override
  State<_TwoWords> createState() => _TwoWordsState();
}

class _TwoWordsState extends State<_TwoWords> {
  final _one = TextEditingController(), _two = TextEditingController();

  @override
  void dispose() {
    _one.dispose();
    _two.dispose();
    super.dispose();
  }

  void _check() => widget.backup.confirm(_one.text, _two.text);

  @override
  Widget build(BuildContext context) {
    final backup = widget.backup, free = backup.isFree;
    final [one, two] = widget.asked.positions;
    return _Page(
      title: 'Type words $one and $two',
      back: free ? backup.back : null,
      children: [
        if (backup.said case final said?) _Said(said),
        WordsField(label: 'Word $one', controller: _one, readOnly: !free, last: false),
        WordsField(label: 'Word $two', controller: _two, readOnly: !free, onDone: _check),
        FilledButton(onPressed: free ? _check : null, child: const Text('Check')),
        OutlinedButton(onPressed: free ? backup.showAgain : null, child: const Text('Show the words again')),
      ],
    );
  }
}
