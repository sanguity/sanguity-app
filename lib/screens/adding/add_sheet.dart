import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../page.dart';
import 'adding_around.dart';

/// "+", at the end of the frame's bar.
class AddButton extends StatelessWidget {
  const AddButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton.filled(
    onPressed: () => unawaited(AddingAround.of(context).add()),
    tooltip: 'Add records',
    icon: LucideIcon(Lucide.plus, color: Look.of(context).onFill),
    style: IconButton.styleFrom(
      minimumSize: const Size.square(48),
      shape: const RoundedRectangleBorder(borderRadius: Look.corner),
    ),
  );
}

/// The same, in the place of a list with nothing in it yet.
class AddRecords extends StatelessWidget {
  const AddRecords({super.key});

  @override
  Widget build(BuildContext context) => switch (AddingAround.maybeOf(context)) {
    final around? => FilledButton(onPressed: () => unawaited(around.add()), child: const Text('Add records')),
    null => const SizedBox.shrink(), // it would lead nowhere
  };
}

/// The ways to add something.
enum AddWay { file, scan, type }

/// Asks which. It ends with it.
class AddSheet extends StatelessWidget {
  const AddSheet(this.profile, {super.key});
  final Profile profile;

  @override
  Widget build(BuildContext context) => SheetBody(
    "Add to ${profile.name}'s records",
    children: [
      ListTile(
        leading: const IconBox(LucideIcon(Lucide.fileUp)),
        title: const Text('A file'),
        subtitle: const Text('A hospital export, a lab PDF, Apple Health, a spreadsheet'),
        onTap: () => Navigator.pop(context, AddWay.file),
      ),
      ListTile(
        leading: const IconBox(LucideIcon(Lucide.scanLine)),
        title: const Text('Scan a page'),
        subtitle: const Text('Take pictures of a paper'),
        onTap: () => Navigator.pop(context, AddWay.scan),
      ),
      ListTile(
        leading: const IconBox(LucideIcon(Lucide.keyboard)),
        title: const Text('Type it in'),
        subtitle: const Text('A result, a visit or a medication'),
        onTap: () => Navigator.pop(context, AddWay.type),
      ),
    ],
  );
}

/// A sheet's parts below its title, scrolled if they don't fit.
class SheetBody extends StatelessWidget {
  const SheetBody(this.title, {super.key, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Named(
    title,
    child: SingleChildScrollView(
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: Look.edge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8), child: Heading(title, small: true)),
            ...children,
          ],
        ),
      ),
    ),
  );
}
