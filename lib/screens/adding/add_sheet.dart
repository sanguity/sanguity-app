import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../page.dart';
import 'adding_around.dart';

/// What "+" does, in the place of a list with nothing in it yet.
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
      for (final (way, icon, said, about) in const [
        (AddWay.file, Lucide.fileUp, 'A file', 'From your hospital, pharmacy or phone'),
        (AddWay.scan, Lucide.camera, 'A paper', 'Point the camera at it'),
        (AddWay.type, Lucide.keyboard, 'Type it in', 'A medicine, a result or a visit'),
      ])
        Padding(
          padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12),
          child: Group(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ListTile(
              leading: IconBox(LucideIcon(icon)),
              title: Text(said),
              subtitle: Text(about),
              onTap: () => Navigator.pop(context, way),
            ),
          ),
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
