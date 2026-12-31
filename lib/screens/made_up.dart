import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../engine/answer.dart' show Failure;
import '../engine/engine.dart' show brokeSaid;
import '../lock/lock.dart';
import '../look.dart';
import '../opening.dart';
import 'adding/add_sheet.dart' show SheetBody;
import 'over.dart';

const madeUpSaid = 'Made-up records', startOwnSaid = 'Start with your own';
const stillThereSaid = "That didn't work, so the made-up records are still here. Try again.";

/// Has the made-up records removed, from the band over every page or from the sheet.
class StartOwn extends ChangeNotifier {
  StartOwn(this._opening, this._say);
  final Opening _opening;

  /// Says why they're still there, over whatever page is open, until the person closes that.
  final Future<void> Function(String said) _say;
  bool _goes = false, _disposed = false;

  /// Whether it's at it, or says why it didn't work.
  bool get goes => _goes;

  Future<void> go() async {
    if (_goes) return; // a second tap
    _goes = true;
    notifyListeners();
    try {
      await _opening.leaveExample();
    } catch (error) {
      final why = Failure(error).said;
      final isExample = switch (_opening.stage) {
        Home(:final isExample) => isExample,
        _ => false, // that has a page of its own, which says it
      };
      if (isExample && !_disposed) await _say(why == brokeSaid ? stillThereSaid : why);
    } finally {
      _goes = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Around the app's Navigator, under its lock: over the made-up records there's a band that says so, whatever page is open. It has
/// the room of the phone's own bar at the top too.
class MadeUpAround extends StatelessWidget {
  const MadeUpAround({super.key, required this.opening, required this.start, required this.child});
  final Opening opening;
  final StartOwn start;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: opening,
    builder: (context, _) {
      final isExample = switch (opening.stage) {
        Home(:final isExample) => isExample,
        _ => false,
      };
      final phone = MediaQuery.of(context);
      // The same parts with and without the band: what's open under it stays as it is
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isExample) _Band(start) else const SizedBox.shrink(),
          Expanded(
            // By itself for a screen reader too: what a sheet leaves out of the page under it isn't the band
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: MediaQuery(data: isExample ? phone.removePadding(removeTop: true) : phone, child: child),
            ),
          ),
        ],
      );
    },
  );
}

/// Its words and its button and nothing more, and no larger than those at the foot, so that a page is left under it.
class _Band extends StatelessWidget {
  const _Band(this.start);
  final StartOwn start;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: Material(
      color: Look.of(context).selected,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 4),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Look.widest),
              child: ListenableBuilder(
                listenable: start,
                builder: (context, _) => MediaQuery.withClampedTextScaling(
                  maxScaleFactor: Look.largest,
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text(madeUpSaid, style: Theme.of(context).textTheme.titleMedium),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 40), // (48 take the tap)
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          ),
                          onPressed: start.goes ? null : () => unawaited(start.go()),
                          child: const Text(startOwnSaid),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What adding to the made-up records, saving them, or choosing what would outlast them leads to. Whether to start with one's own.
Future<bool> askToStart(BuildContext context, Lock lock) async =>
    await openSheet<bool>(
      context,
      until: lock,
      builder: (context) => SheetBody(
        'These records are made up',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Look.edge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                const Text('Start with your own to add yours.'),
                const SizedBox(height: 4),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text(startOwnSaid)),
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
              ],
            ),
          ),
        ],
      ),
    ) ??
    false;
