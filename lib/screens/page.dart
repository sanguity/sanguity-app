import 'package:material_ui/material_ui.dart';

/// Every screen, for now: its parts below each other, scrolled if they don't fit.
class PlainPage extends StatelessWidget {
  const PlainPage({super.key, this.bar, required this.children});
  final AppBar? bar;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: bar,
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: children),
        ),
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
    final styles = Theme.of(context).textTheme;
    return Semantics(header: true, child: Text(text, style: small ? styles.titleMedium : styles.headlineSmall));
  }
}

/// A page that takes another's place without being a route of its own. It's named as a route is, so a screen reader says it
/// when it comes.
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

/// News on a page, read out as it comes.
class Said extends StatelessWidget {
  const Said(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Text(text));
}
