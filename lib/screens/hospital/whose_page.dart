import 'dart:async';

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
class WhosePage extends StatefulWidget {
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

  /// Everybody who is here, and the one among them that it surely is: not who shows, or nobody would be asked.
  final List<Profile> people;
  final Profile? same;

  /// Makes a new person with that first name. Returns why it wasn't taken; null when another page takes this one's place.
  final Future<String?> Function() add;
  final void Function(Profile profile) choose;

  /// They aren't to be added.
  final VoidCallback leave;

  @override
  State<WhosePage> createState() => _WhosePageState();
}

class _WhosePageState extends State<WhosePage> {
  bool _adds = false;
  String? _refused;

  Future<void> _add() async {
    if (_adds) return;
    setState(() {
      _adds = true;
      _refused = null;
    });
    final refused = await widget.add();
    if (!mounted) return;
    setState(() {
      _adds = false;
      _refused = refused;
    });
  }

  @override
  Widget build(BuildContext context) {
    final WhosePage(:hospital, :born, :people, :same, :choose, :leave) = widget;
    final name = oneLine(widget.name), first = firstNameOf(name), small = Theme.of(context).textTheme.bodySmall;
    final others = [
      for (final one in people)
        if (one.id != same?.id) one,
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => didPop || _adds ? null : leave(),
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
                      : 'Born ${When.onDay(born).said(context)}',
                ),
                Text('From ${nameOf(hospital)}', style: small),
              ],
            ),
          ),
          if (_refused case final refused?) Wrong(refused),
          Late(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Look.gap,
              children: [
                if (same != null)
                  FilledButton(
                    onPressed: _adds ? null : () => choose(same),
                    child: RoomyWords("Add to ${same.name}'s records"),
                  ),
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
                            enabled: !_adds,
                            onTap: () => choose(one),
                          ),
                        ],
                      ],
                    ),
                  ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
                  onPressed: _adds ? null : leave,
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
    void add() => unawaited(_add());
    return leads
        ? FilledButton(onPressed: _adds ? null : add, child: words)
        : OutlinedButton(onPressed: _adds ? null : add, child: words);
  }
}
