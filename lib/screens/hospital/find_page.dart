import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../hospital/whose.dart' show oneLine;
import '../../hospitals.dart';
import '../../look.dart';
import '../adding/add_sheet.dart' show AddWay, AddWayRow;
import '../page.dart';
import '../search_field.dart';
import '../shape.dart';
import 'words.dart';

const mostAreHereSaid = 'Most hospitals that use MyChart are here.';
const notOnListSaid = 'Not on the list.';
const tryNameSaid = "Try its name without the town. Some hospitals aren't here yet.";
const typeMoreSaid = 'Type more of the name to see others.';

typedef Found = ({List<Hospital> found, bool more});

/// Where somebody looks for their hospital, by its name or town, in the list that comes with the app.
class FindPage extends StatefulWidget {
  const FindPage({super.key, required this.find, required this.choose, required this.other, this.practice});

  /// Throws [NoHospitals] where the list can't be read.
  final Future<Found> Function(String typed) find;
  final void Function(Hospital hospital) choose;

  /// Another way to bring records in, for a hospital that isn't there.
  final void Function(AddWay way) other;

  /// Epic's own, in a build for trying.
  final Hospital? practice;

  @override
  State<FindPage> createState() => _FindPageState();
}

class _FindPageState extends State<FindPage> {
  final _words = TextEditingController();
  Timer? _soon;
  int _asked = 0; // only the last one's answer counts
  Found? _found;
  String? _wrong;

  @override
  void dispose() {
    _soon?.cancel();
    _words.dispose();
    super.dispose();
  }

  String get _typed => _words.text.trim();

  void _types(String _) {
    _soon?.cancel();
    _asked++;
    if (_typed.isNotEmpty) {
      _soon = Timer(searchPause, () => unawaited(_look()));
    } else {
      _found = _wrong = null;
    }
    setState(() {});
  }

  Future<void> _look() async {
    final mine = ++_asked;
    Found? found;
    String? wrong;
    try {
      found = await widget.find(_typed);
    } on NoHospitals catch (e) {
      wrong = e.said;
    }
    if (!mounted || mine != _asked) return;
    setState(() {
      _found = found;
      _wrong = wrong;
    });
  }

  @override
  Widget build(BuildContext context) => StepPage(
    title: findHospitalSaid,
    back: () => Navigator.maybePop(context),
    children: [
      SearchField(words: _words, label: 'Hospital, clinic or town', opensKeyboard: true, typed: _types),
      ..._under(),
    ],
  );

  List<Widget> _under() {
    if (_typed.isEmpty) {
      return [
        const Text(mostAreHereSaid),
        if (widget.practice case final practice?) _list([practice]),
      ];
    }
    if (_wrong case final wrong?) {
      return [Wrong(wrong), OutlinedButton(onPressed: () => unawaited(_look()), child: const Text('Try again'))];
    }
    return switch (_found) {
      null => const [GreyShape()],
      (found: [], more: _) => [
        Semantics(liveRegion: true, child: const Heading(notOnListSaid, small: true)),
        const Text(tryNameSaid),
        _card([for (final way in AddWay.values) AddWayRow(way, onTap: () => widget.other(way))]),
      ],
      (:final found, :final more) => [_list(found), if (more) const Text(typeMoreSaid)],
    };
  }

  Widget _list(List<Hospital> all) =>
      _card([for (final hospital in all) HospitalRow(hospital, onTap: () => widget.choose(hospital))]);

  static Widget _card(List<Widget> rows) => Group(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row),
        ],
      ],
    ),
  );
}

/// One of the list: what it's called, which of its places was found, and where that is.
class HospitalRow extends StatelessWidget {
  const HospitalRow(this.hospital, {super.key, required this.onTap});
  final Hospital hospital;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: ListTile(
        title: Text(nameOf(hospital)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [if (hospital.site case final site?) Text(oneLine(site)), Text(placeOf(hospital))],
        ),
        onTap: onTap,
      ),
    ),
  );
}
