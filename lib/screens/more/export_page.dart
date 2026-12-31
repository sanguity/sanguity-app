import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../export.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../../shown.dart';
import '../frame.dart';
import '../page.dart';
import '../shape.dart';

/// Saves a file with all that can be read of one person's records. It's also the way out of records that are damaged, so
/// it's there whatever else can't be shown.
class ExportPage extends StatefulWidget {
  const ExportPage({
    super.key,
    required this.profile,
    required this.more,
    required this.lock,
    required this.phone,
    required this.folder,
  });
  final Profile profile;
  final More more;
  final Lock lock;
  final Phone phone;

  /// The app's own folder on the phone.
  final String folder;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  late final _export = Export(widget.more, widget.phone, widget.lock, folder: widget.folder);
  late final _page = Shown<ProfilePage>(widget.lock, widget.more.page);

  @override
  void initState() {
    super.initState();
    unawaited(_page.again());
  }

  @override
  void dispose() {
    _export.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RecordPage(
    profile: widget.profile,
    title: MoreRow.export,
    child: ListenableBuilder(
      listenable: Listenable.merge([_export, _page]),
      builder: (context, _) => PageBody(
        children: [
          const Heading(MoreRow.export),
          Text("One file with everything that can be read in ${widget.profile.name}'s records."),
          ...switch ((_page.now, _page.broken)) {
            (final now?, _) => [if (now.unread case final said?) Note(said), Note(now.exportSaid)],
            (_, final broken?) when broken.damaged => [
              Damaged(broken.said, saves: false),
              const Note(exportAnyoneSaid),
            ],
            (_, final broken?) => [
              Broken(broken, tryAgain: () => unawaited(_page.again())),
              const Note(exportAnyoneSaid),
            ],
            _ => const [GreyShape(lines: 1, hasCard: false)],
          },
          // What isn't in the file: before it's saved, and afterwards
          if (_export.left case final left?) Semantics(liveRegion: true, child: Note(left)),
          ..._parts(),
          const _Opens(),
        ],
      ),
    ),
  );

  List<Widget> _parts() => switch (_export.step) {
    ExportStep.rest => [
      if (_export.said case final said?) Said(said),
      FilledButton(
        // (not before they've read who can read the file, or that it can't be said)
        onPressed: _page.now == null && _page.broken == null ? null : () => unawaited(_export.make()),
        child: RoomyWords("Export ${widget.profile.name}'s records"),
      ),
    ],
    ExportStep.making => [
      Said(_export.isStopping ? 'Stopping…' : 'Making the file. This can take a few minutes.'),
      const Waiting(),
      OutlinedButton(onPressed: _export.isStopping ? null : _export.stop, child: const Text('Stop')),
    ],
    ExportStep.made => [
      Late(
        key: const ValueKey(ExportStep.made),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Look.gap,
          children: [
            FilledButton(onPressed: _export.save, child: const Text('Save the file')),
            OutlinedButton(onPressed: _export.stop, child: const Text("Don't save it")),
          ],
        ),
      ),
    ],
    ExportStep.saving => const [Said('Saving the file…'), Waiting()],
    ExportStep.savingLong => [
      const Said('Saving the file…'),
      OutlinedButton(onPressed: _export.stop, child: const Text('Stop waiting')),
    ],
  };
}

/// How whoever gets the file opens it: as the file's own README.txt says it (the engine's phone_export.py), in short.
class _Opens extends StatelessWidget {
  const _Opens();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      Heading('To open it on another phone', small: true),
      Text(
        'Install Sanguity there, make a person, tap Add records and choose this file. Choose the zip file itself, not one of '
        'the files in it.',
      ),
      Text('Without Sanguity, any documents, photos and added files in it can be opened on a computer.'),
    ],
  );
}
