import 'package:material_ui/material_ui.dart';

import '../../hospital/sender.dart' show HospitalFault, Trouble;
import '../../hospital/whose.dart';
import '../../hospitals.dart';
import '../../look.dart';
import '../../motion.dart';
import '../page.dart';
import 'words.dart';

const didntFinishSaid = "That didn't finish", nothingAddedSaid = 'Nothing was added.';

/// While the records come from a hospital, and why they didn't. Leaving it is Cancel, and then there's nothing of them.
class GettingPage extends StatelessWidget {
  const GettingPage({
    super.key,
    required this.hospital,
    required this.name,
    required this.isTheirs,
    required this.came,
    this.fault,
    this.isStopping = false,
    required this.cancel,
    required this.tryAgain,
    required this.signIn,
    required this.close,
  });
  final Hospital hospital;

  /// As the hospital has it; it can be empty.
  final String name;

  /// Whether who holds the phone is who the records are of, as far as anybody knows: at the first start.
  final bool isTheirs;

  /// How many there are so far of each kind, by lib/hospital's names for them.
  final Map<String, int> came;

  /// Why it ended, if it did.
  final HospitalFault? fault;
  final bool isStopping;

  /// null: it can't be stopped just now.
  final VoidCallback? cancel;
  final VoidCallback tryAgain, signIn, close;

  String get _title {
    final first = firstNameOf(name);
    if (isTheirs) return first.isEmpty ? 'Getting your records.' : 'Hi $first. Getting your records.';
    return first.isEmpty ? 'Getting the records.' : "Getting $first's records.";
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !isStopping) fault == null ? cancel?.call() : close();
    },
    // (each is a page of its own to a screen reader, which hears the start and the end)
    child: fault == null ? _getting(context) : _ended(context, fault!),
  );

  Widget _getting(BuildContext context) {
    final all = came.values.fold(0, (sum, n) => sum + n), small = Theme.of(context).textTheme.bodySmall;
    final many = MaterialLocalizations.of(context).formatDecimal(all);
    final kinds = [
      for (final MapEntry(:key, :value) in came.entries)
        if (value > 0) key,
    ];
    return StepPage(
      key: const ValueKey('getting'),
      title: _title,
      hasBack: false,
      children: [
        Text('From ${nameOf(hospital)}', style: small),
        if (!Motion.isOff(context)) const ExcludeSemantics(child: LinearProgressIndicator()),
        if (all > 0) ...[
          Semantics(
            container: true,
            label: '$many so far',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(many, style: Look.leadingValueOf(context, many)),
                Text('so far', style: small),
              ],
            ),
          ),
          Text(capital(kinds.join(', '))),
        ],
        OutlinedButton(onPressed: isStopping ? null : cancel, child: Text(isStopping ? 'Stopping…' : 'Cancel')),
      ],
    );
  }

  Widget _ended(BuildContext context, HospitalFault fault) => StepPage(
    key: const ValueKey('ended'),
    title: didntFinishSaid,
    live: true,
    hasBack: false,
    children: [
      Text(fault.said),
      if (!fault.said.toLowerCase().contains('nothing was added')) const Text(nothingAddedSaid),
      fault.trouble == Trouble.signIn
          ? FilledButton(onPressed: signIn, child: const Text(signInAgainButtonSaid))
          : FilledButton(onPressed: tryAgain, child: const Text('Try again')),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
        onPressed: close,
        child: const Text('Close'),
      ),
    ],
  );
}
