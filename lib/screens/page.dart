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
    return Semantics(
      header: true,
      child: Text(text, style: small ? styles.titleMedium : styles.headlineSmall),
    );
  }
}
