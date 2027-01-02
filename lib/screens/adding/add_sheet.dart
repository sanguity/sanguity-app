import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../hospital/words.dart' show findHospitalSaid;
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
enum AddWay {
  file(Lucide.fileUp, 'A file', 'From your hospital, pharmacy or phone'),
  scan(Lucide.camera, 'A paper', 'Point the camera at it'),
  type(Lucide.keyboard, 'Type it in', 'A medicine, a result or a visit');

  const AddWay(this.icon, this.said, this.about);
  final Lucide icon;
  final String said, about;
}

/// One of them, as a row.
class AddWayRow extends StatelessWidget {
  const AddWayRow(this.way, {super.key, required this.onTap});
  final AddWay way;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      ListTile(leading: IconBox(LucideIcon(way.icon)), title: Text(way.said), subtitle: Text(way.about), onTap: onTap);
}

/// The way to the list of hospitals, as another of those rows. It comes first.
class FindHospitalRow extends StatelessWidget {
  const FindHospitalRow({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const IconBox(LucideIcon(Lucide.stethoscope)),
    title: const Text(findHospitalSaid),
    subtitle: const Text('Sign in there, and your records come'),
    onTap: onTap,
  );
}

/// Asks which. It ends with it.
class AddSheet extends StatelessWidget {
  const AddSheet(this.profile, {super.key, this.findHospital});
  final Profile profile;

  /// To the list of hospitals, once this is closed. null: this build can't connect to any.
  final VoidCallback? findHospital;

  @override
  Widget build(BuildContext context) => SheetBody(
    "Add to ${profile.name}'s records",
    children: [
      if (findHospital case final find?)
        _card(
          FindHospitalRow(
            onTap: () {
              Navigator.pop(context);
              find();
            },
          ),
        ),
      for (final way in AddWay.values) _card(AddWayRow(way, onTap: () => Navigator.pop(context, way))),
    ],
  );

  static Widget _card(Widget row) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12),
    child: Group(padding: const EdgeInsets.symmetric(vertical: 10), child: row),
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
