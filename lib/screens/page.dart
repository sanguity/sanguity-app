import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../doses.dart' show justNow;
import '../engine/answer.dart';
import '../engine/engine.dart' show brokeSaid;
import '../icon.dart';
import '../look.dart';
import '../lucide.dart';
import 'steady.dart';
import 'whole.dart';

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

/// A tab's part of the frame, or one of the app's own pages. How far it was scrolled is kept while something else has the frame's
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
    child: Steady(
      child: PageBody(
        key: PageStorageKey(name),
        partsKey: const PageStorageKey('parts'),
        refresh: refresh,
        children: children,
      ),
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.small = false});
  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final style = small ? Look.of(context).smallHeading : Look.headlineOf(context, text);
    return Semantics(header: true, child: Whole(text, style: style));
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
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: Look.card, boxShadow: look.shadow),
      child: Material(
        color: look.surface,
        borderRadius: Look.card,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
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
            Expanded(child: Whole(text)),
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
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Whole(text));
}

const pageBrokeSaid = "Something went wrong inside the app, so this couldn't be shown.";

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
            // (the sentence for anything that broke asks about saving, and nothing was saved here)
            Said(failure.said == brokeSaid ? pageBrokeSaid : failure.said),
            OutlinedButton(onPressed: tryAgain, child: const Text('Try again')),
          ],
        );
}

/// Where to go from damaged records, for whatever page meets them. Around the app's Navigator, as any page may.
class WaysOn extends InheritedWidget {
  const WaysOn({super.key, required this.save, required this.bringBack, required super.child});

  /// To the page that saves what can be read of the person that [context]'s page is about.
  final void Function(BuildContext context) save;

  /// To the page about a backup in the place of what's here.
  final VoidCallback bringBack;

  /// null: a page by itself, as in a test.
  static WaysOn? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<WaysOn>();

  @override
  bool updateShouldNotify(WaysOn old) => false; // both are the app's, as long as it's there
}

const saveWhatCanSaid = 'Save what can be read', bringBackSaid = 'Bring back a backup';

/// In the place of a person's records that can't be put together any more, on every tab and page.
class Damaged extends StatelessWidget {
  const Damaged(this.said, {super.key, this.saves = true});

  /// The engine's words.
  final String said;

  /// Whether to offer the page that saves what can be read: not on that page.
  final bool saves;

  @override
  Widget build(BuildContext context) {
    final ways = WaysOn.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        Semantics(liveRegion: true, child: Note(said)),
        if (ways != null) ...[
          if (saves) FilledButton(onPressed: () => ways.save(context), child: const Text(saveWhatCanSaid)),
          OutlinedButton(onPressed: ways.bringBack, child: const Text(bringBackSaid)),
        ],
      ],
    );
  }
}

/// Takes no tap for a moment after it came, as that was meant for what stood there before.
class Late extends StatefulWidget {
  const Late({super.key, required this.child});
  final Widget child;

  @override
  State<Late> createState() => _LateState();
}

class _LateState extends State<Late> {
  bool _takes = false;
  late final Timer _soon;

  @override
  void initState() {
    super.initState();
    _soon = Timer(justNow, () => setState(() => _takes = true));
  }

  @override
  void dispose() {
    _soon.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(absorbing: !_takes, child: widget.child);
}

/// For a button that takes records away for good.
ButtonStyle takesAway(BuildContext context) {
  final look = Look.of(context);
  return FilledButton.styleFrom(backgroundColor: look.crit, foregroundColor: look.onFill);
}

/// A button's words with somebody's name in them, which may take several lines.
class RoomyWords extends StatelessWidget {
  const RoomyWords(this.said, {super.key});
  final String said;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(said, textAlign: TextAlign.center),
  );
}

/// While something is asked for, after a tap. A page that comes for the first time has a GreyShape.
class Waiting extends StatelessWidget {
  const Waiting({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(12),
    child: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading')),
  );
}

/// As [Wrong], of more than one thing.
class Wrongs extends StatelessWidget {
  const Wrongs(this.all, {super.key});
  final Iterable<String> all;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [for (final said in all) Wrong(said)],
  );
}

/// Why something wasn't taken, said where it was typed.
class Wrong extends StatelessWidget {
  const Wrong(this.said, {super.key});
  final String said;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true, // so that a screen reader can be led to it (showAt)
    liveRegion: true,
    child: Whole(said, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Look.of(context).crit)),
  );
}
