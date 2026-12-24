import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../changes.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../more.dart';
import '../../shown.dart';
import '../page.dart';

/// "Also saved": what's kept of the person that the app has no page for, below More's list. Nothing where there's nothing.
class AlsoSavedPart extends StatefulWidget {
  const AlsoSavedPart({super.key, required this.more, required this.lock, required this.changes});
  final More more;
  final Lock lock;
  final Changes changes;

  @override
  State<AlsoSavedPart> createState() => _AlsoSavedPartState();
}

class _AlsoSavedPartState extends State<AlsoSavedPart> {
  late final _also = Shown<AlsoSaved>(widget.lock, widget.more.also);

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _also.dispose();
    super.dispose();
  }

  void _again() => unawaited(_also.again());

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _also,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: switch ((_also.now, _also.broken)) {
        (final now?, _) => [
          if (now.unread case final said?) Note(said),
          if (now.kinds.isNotEmpty) ...[
            const Heading('Also saved', small: true),
            Group(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [for (final said in now.kinds) Text(said)],
              ),
            ),
            if (now.said case final said?) Text(said, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
        (_, final broken?) => [Broken(broken, tryAgain: _again)],
        _ => const [], // it comes below the list, and nobody waits for it
      },
    ),
  );
}
