import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../adding/add_sheet.dart';
import '../adding/adding_around.dart' show IconBox;

/// What can be typed in.
enum TypeKind {
  labs('Lab results', Lucide.testTubeDiagonal),
  visit('A visit', Lucide.stethoscope),
  med('A medication', Lucide.pill);

  const TypeKind(this.said, this.icon);
  final String said;
  final Lucide icon;
}

/// Asks which. It ends with it.
class TypeSheet extends StatelessWidget {
  const TypeSheet(this.profile, {super.key});
  final Profile profile;

  @override
  Widget build(BuildContext context) => SheetBody(
    "Type into ${profile.name}'s records",
    children: [
      for (final kind in TypeKind.values)
        ListTile(
          leading: IconBox(LucideIcon(kind.icon)),
          title: Text(kind.said),
          onTap: () => Navigator.pop(context, kind),
        ),
    ],
  );
}
