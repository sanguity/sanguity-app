import 'package:material_ui/material_ui.dart';

import '../../hospital/whose.dart';
import '../../hospitals.dart';
import '../../look.dart';
import '../../opening.dart' show Profile;
import '../../when.dart';
import '../frame.dart' show Avatar;
import '../page.dart';
import 'words.dart';

/// Whose records a hospital's are, where that isn't surely the person who shows. Nothing of them is saved before it's answered.
///
/// It comes by itself, so for a moment it takes no tap: that was meant for what was there before.
class WhosePage extends StatelessWidget {
  const WhosePage({
    super.key,
    required this.hospital,
    required this.name,
    required this.born,
    required this.people,
    required this.same,
    required this.add,
    required this.choose,
    required this.leave,
  });
  final Hospital hospital;

  /// As the hospital has them: the name can be empty.
  final String name;
  final DateTime? born;

  /// Everybody who is here, and the one among them that it may well be.
  final List<Profile> people;
  final Profile? same;

  /// To a new person's, who is made once the records came.
  final VoidCallback add;
  final void Function(Profile profile) choose;

  /// They aren't to be added.
  final VoidCallback leave;

  @override
  Widget build(BuildContext context) {
    final name = oneLine(this.name),
        same = this.same,
        first = firstNameOf(name),
        small = Theme.of(context).textTheme.bodySmall;
    final others = [
      for (final one in people)
        if (one.id != same?.id) one,
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : leave(),
      child: StepPage(
        title: 'Whose records are these?',
        live: true,
        hasBack: false,
        children: [
          Group(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                name.isEmpty ? const Text("The hospital didn't say their name.") : Heading(name, small: true),
                Text(
                  born == null
                      ? "The hospital didn't say when they were born."
                      : 'Born ${When.onDay(born!).said(context)}',
                ),
                Text('From ${nameOf(hospital)}', style: small),
              ],
            ),
          ),
          Late(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Look.gap,
              children: [
                if (same != null)
                  FilledButton(onPressed: () => choose(same), child: RoomyWords("Add to ${same.name}'s records")),
                _new(first, leads: same == null),
                if (others.isNotEmpty)
                  Group(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final (index, one) in others.indexed) ...[
                          if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
                          ListTile(
                            leading: Avatar(one),
                            title: Text("Add to ${one.name}'s records"),
                            onTap: () => choose(one),
                          ),
                        ],
                      ],
                    ),
                  ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
                  onPressed: leave,
                  child: const Text("Don't add"),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _new(String first, {required bool leads}) {
    final words = RoomyWords(first.isEmpty ? 'Add a new person' : 'Add $first as a new person');
    return leads ? FilledButton(onPressed: add, child: words) : OutlinedButton(onPressed: add, child: words);
  }
}
