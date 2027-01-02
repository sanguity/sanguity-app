import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../engine/engine.dart' show brokeSaid;
import '../../hospital/sender.dart' show HospitalFault;
import '../../hospital/updating.dart';
import '../../hospitals.dart';
import '../../icon.dart';
import '../../log.dart';
import '../../lucide.dart';
import '../page.dart';
import 'words.dart';

const onItsPageSaid = "You sign in on the hospital's own page, as you do for MyChart.";
const neverSeesSaid = 'Sanguity never sees your password.';
const chooseYearSaid = 'When it asks for how long, choose 1 year, so that your records stay up to date.';
const goToSignInSaid = 'Go to sign in', openingSaid = 'Opening…', signsInSaid = 'Signing you in…';
const notFinishedSaid = "You didn't finish signing in. Nothing was added.";

/// Before the hospital's own page for signing in, and where the person is again if nothing came of that.
class SignInPage extends StatefulWidget {
  const SignInPage(this.hospital, {super.key, required this.signIn, required this.left, this.updates = updatesRecords});
  final Hospital hospital;

  /// Opens the hospital's page. Whether they signed in, and another page takes this one's place; false where they closed it or
  /// said no. It calls its argument once they're back, signed in. Throws a [HospitalFault].
  final Future<bool> Function(VoidCallback isBack) signIn;

  /// They went back while it was signing them in.
  final VoidCallback left;

  /// Whether the records are fetched again later.
  final bool updates;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  bool _opens = false, _signsIn = false, _isBack = false;
  String? _wrong;

  Future<void> _go() async {
    if (_opens) return; // a second tap, before the button is drawn as off
    setState(() {
      _opens = true;
      _isBack = false;
      _wrong = null;
    });
    var isIn = false;
    String? wrong;
    try {
      isIn = await widget.signIn(() => mounted ? setState(() => _signsIn = true) : null);
    } on HospitalFault catch (e) {
      wrong = e.said;
    } catch (e, stack) {
      logBroke('signing in to a hospital', e, stack);
      wrong = brokeSaid;
    }
    if (!mounted) return;
    setState(() {
      _opens = _signsIn = false;
      _isBack = !isIn && wrong == null;
      _wrong = wrong;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_opens || _signsIn, // the hospital's page would else open over whatever they went back to
    onPopInvokedWithResult: (didPop, _) => didPop && _signsIn ? widget.left() : null,
    child: StepPage(
      title: nameOf(widget.hospital),
      back: _opens && !_signsIn ? null : () => Navigator.maybePop(context),
      children: [
        Text(placeOf(widget.hospital), style: Theme.of(context).textTheme.bodySmall),
        Group(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _line(Lucide.user, onItsPageSaid),
              _line(Lucide.eyeOff, neverSeesSaid),
              _line(Lucide.rotateCw, widget.updates ? chooseYearSaid : onlyOnceSaid),
            ],
          ),
        ),
        if (_isBack) const Said(notFinishedSaid),
        if (_wrong case final wrong?) Wrong(wrong),
        FilledButton(
          onPressed: _opens ? null : () => unawaited(_go()),
          child: Text(
            _signsIn
                ? signsInSaid
                : _opens
                ? openingSaid
                : goToSignInSaid,
          ),
        ),
      ],
    ),
  );

  static Widget _line(Lucide icon, String said) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      LucideIcon(icon),
      Expanded(child: Text(said)),
    ],
  );
}
