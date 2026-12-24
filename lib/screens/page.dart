import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/answer.dart';
import '../icon.dart';
import '../look.dart';
import '../lucide.dart';

/// Names what it holds as a page's route is named, so a screen reader says it when it comes. It has to be another part of
/// the screen than the page before it, by its place or its key: one that only changes its words isn't said.
class Named extends StatelessWidget {
  const Named(this.name, {super.key, required this.child});
  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true, label: name, child: child);
}

/// A page's parts below each other, scrolled if they don't fit.
class PageBody extends StatelessWidget {
  const PageBody({super.key, this.partsKey, this.refresh, required this.children});

  /// Of all the parts together.
  final Key? partsKey;

  /// What a pull down does.
  final Future<void> Function()? refresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => switch (refresh) {
    final refresh? => RefreshIndicator(onRefresh: refresh, child: _parts(const AlwaysScrollableScrollPhysics())),
    null => _parts(null),
  };

  Widget _parts(ScrollPhysics? physics) => SingleChildScrollView(
    physics: physics,
    padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Look.widest),
        child: Column(
          key: partsKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Look.gap,
          children: children,
        ),
      ),
    ),
  );
}

/// A tab's part of the frame, or a page of More's. How far it was scrolled is kept while something else has the frame's
/// place. Anything in it that scrolls by itself, such as a sideways row, needs a PageStorageKey of its own for that:
/// those without one all share one place, which isn't the page's.
class TabBody extends StatelessWidget {
  const TabBody(this.name, {super.key, this.refresh, required this.children});
  final String name;

  /// What a pull down does.
  final Future<void> Function()? refresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Named(
    name,
    child: PageBody(
      key: PageStorageKey(name),
      partsKey: const PageStorageKey('parts'),
      refresh: refresh,
      children: children,
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.small = false});
  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Semantics(header: true, child: Text(text, style: small ? styles.titleMedium : styles.headlineSmall));
  }
}

/// A page that takes another's place without being a route of its own.
class StepPage extends StatelessWidget {
  const StepPage({
    super.key,
    required this.title,
    this.live = false,
    this.hasBack = true,
    this.back,
    required this.children,
  });
  final String title;

  /// Whether it's news, to be read out as it comes.
  final bool live;

  /// Whether there's a way back: an iPhone has no Back of its own.
  final bool hasBack;

  /// null: not just now.
  final VoidCallback? back;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Named(
    title,
    child: Scaffold(
      appBar: hasBack ? AppBar(leading: BackArrow(back)) : null,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(top: hasBack ? 0 : Look.edge),
          child: PageBody(
            children: [
              Semantics(liveRegion: live, child: Heading(title)),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// Not a BackButton: without [back] that goes back by itself.
class BackArrow extends StatelessWidget {
  const BackArrow(this.back, {super.key});

  /// null: not just now.
  final VoidCallback? back;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: back,
    icon: const BackButtonIcon(),
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
  );
}

/// What belongs together, on a ground of its own.
class Group extends StatelessWidget {
  const Group({super.key, this.padding = const EdgeInsets.all(Look.edge), required this.child});
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Material(
      color: look.surface,
      shape: RoundedRectangleBorder(
        borderRadius: Look.cardCorner,
        side: BorderSide(color: look.ring),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Something to be careful about.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: look.warnGround, borderRadius: Look.corner),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            LucideIcon(Lucide.triangleAlert, color: look.warn),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

/// News on a page, read out as it comes.
class Said extends StatelessWidget {
  const Said(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Text(text));
}

/// In the place of what couldn't be shown.
class Broken extends StatelessWidget {
  const Broken(this.failure, {super.key, required this.tryAgain});
  final Failure failure;
  final VoidCallback tryAgain;

  @override
  Widget build(BuildContext context) => failure.damaged
      ? Damaged(failure.said)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Look.gap,
          children: [
            Said(failure.said),
            OutlinedButton(onPressed: tryAgain, child: const Text('Try again')),
          ],
        );
}

const bringBackSaid =
    'A backup can only be brought back to a phone without records. Remove Sanguity from this phone, install it again, '
    'and choose "I have a backup". That deletes everything that is in Sanguity on this phone, for everyone in it, so '
    'make sure you have the backup first.';

/// In the place of a person's records that can't be put together any more, on every tab.
class Damaged extends StatelessWidget {
  const Damaged(this.said, {super.key, this.save});

  /// The engine's words.
  final String said;

  /// Saves what can be read to a file; null: there's no way to yet.
  final VoidCallback? save;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      Semantics(liveRegion: true, child: Note(said)),
      if (save != null) FilledButton(onPressed: save, child: const Text('Save what can be read')),
      OutlinedButton(
        onPressed: () => unawaited(
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              title: const Text('Bring back a backup'),
              content: const Text(bringBackSaid),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
            ),
          ),
        ),
        child: const Text('Bring back a backup'),
      ),
    ],
  );
}

/// While something is asked for.
class Waiting extends StatelessWidget {
  const Waiting({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(12),
    child: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading')),
  );
}

/// Why something wasn't taken, said where it was typed.
class Wrong extends StatelessWidget {
  const Wrong(this.said, {super.key});
  final String said;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(said, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Look.of(context).crit)),
  );
}
