import 'dart:async';
import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../logo.dart';
import '../look.dart';
import 'about_screen.dart' show openPrivacy, privacyPolicyIn;
import 'hospital/words.dart' show findHospitalSaid;
import 'page.dart';

/// The first page's words, in the two lines they have; a screen reader reads them as one.
const firstSaid = 'Your health,\nin one place.', staysSaid = 'It stays on this phone, and only there.';

/// The same where a hospital can be asked for records: then the app connects to that.
const keptHereSaid = 'Your records stay on this phone.';
const otherWaySaid = 'Start another way';
const lookAroundSaid = 'Look around first';

/// Where there are no records: from here the first profile is made, on a page of its own over this one, or a backup brought back.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.start,
    required this.lookAround,
    required this.useBackup,
    this.findHospital,
    this.said,
  });

  /// Makes the profile. Returns why the name wasn't taken; null when another screen takes this one's place.
  final Future<String?> Function(String name) start;

  /// Makes the made-up records, and another screen takes this one's place meanwhile.
  final VoidCallback lookAround;
  final VoidCallback useBackup;

  /// To the list of hospitals, whose page is given the way to the name, for who has records some other way. null: this build
  /// can't connect to any.
  final void Function(VoidCallback otherWay)? findHospital;

  /// Why there are no made-up records, where they were asked for.
  final String? said;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  String _typed = ''; // on the page for the name, which can be left and opened again
  NavigatorState? _navigator;
  Route<void>? _naming;
  String? _policy;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    unawaited(_findPolicy(DefaultAssetBundle.of(context)));
  }

  Future<void> _findPolicy(AssetBundle files) async {
    final policy = await privacyPolicyIn(files);
    if (mounted && policy != null) setState(() => _policy = policy);
  }

  /// The page for the name goes with this one, whatever comes in its place: the records, or why there are none.
  @override
  void dispose() {
    if ((_navigator, _naming) case (final navigator?, final page?)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (page.isActive) navigator.removeRoute(page); // (nothing can be taken away in the middle of a frame)
      });
    }
    super.dispose();
  }

  /// A second tap, or one on the other button, before the first one's page is there.
  bool get _isLeft => !(ModalRoute.of(context)?.isCurrent ?? true);

  void _name() {
    if (_isLeft) return;
    final page = _naming = MaterialPageRoute<void>(
      builder: (_) => _NamePage(typed: _typed, types: (name) => _typed = name, start: widget.start),
    );
    (_navigator = Navigator.of(context)).push(page);
  }

  void _useBackup() {
    if (!_isLeft) widget.useBackup();
  }

  void _findHospital() {
    if (!_isLeft) widget.findHospital!(_name);
  }

  void _lookAround() {
    if (!_isLeft) widget.lookAround();
  }

  @override
  Widget build(BuildContext context) {
    final said = firstSaid.replaceAll('\n', ' '), styles = Theme.of(context).textTheme;
    final connects = widget.findHospital != null;
    return Named(
      said,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, room) => SingleChildScrollView(
              padding: const EdgeInsets.all(Look.edge),
              child: Center(
                child: ConstrainedBox(
                  // (an iPhone can open the app before the page has any height)
                  constraints: BoxConstraints(maxWidth: Look.widest, minHeight: max(0, room.maxHeight - 2 * Look.edge)),
                  // The buttons at the foot, and the words in the middle of what's left, as long as all of it has room
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox.shrink(),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Logo(height: 69),
                            const SizedBox(height: 26),
                            Semantics(
                              header: true,
                              child: Text(
                                firstSaid,
                                style: Look.headlineOf(context, firstSaid, leads: true),
                                semanticsLabel: said,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              connects ? keptHereSaid : staysSaid,
                              style: styles.bodyMedium!.copyWith(color: Look.of(context).muted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          if (widget.said case final said?) Wrong(said),
                          if (connects) ...[
                            FilledButton(onPressed: _findHospital, child: const Text(findHospitalSaid)),
                            TextButton(onPressed: _name, child: const Text(otherWaySaid)),
                          ] else
                            FilledButton(onPressed: _name, child: const Text('Get started')),
                          TextButton(onPressed: _lookAround, child: const Text(lookAroundSaid)),
                          TextButton(onPressed: _useBackup, child: const Text('I have a backup')),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('Not medical advice', textAlign: TextAlign.center, style: styles.bodySmall),
                              if (_policy case final policy?)
                                TextButton(
                                  onPressed: () => _isLeft ? null : openPrivacy(context, policy),
                                  child: const Text('Privacy'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NamePage extends StatefulWidget {
  const _NamePage({required this.typed, required this.types, required this.start});

  /// What was typed the last time this page was open.
  final String typed;
  final ValueChanged<String> types;
  final Future<String?> Function(String name) start;

  @override
  State<_NamePage> createState() => _NamePageState();
}

class _NamePageState extends State<_NamePage> {
  late final _name = TextEditingController(text: widget.typed);
  String? _refused; // why the name wasn't taken
  bool _saving = false;
  final _why = GlobalKey(), _goOn = GlobalKey();

  /// Also as the keyboard comes back, which it does after the answer: the field has no keys while the name is on its way.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.viewInsetsOf(context);
    if (_refused != null) _showWhy();
  }

  /// Why, and the button under it, above the keyboard; where both have no room, the words from their beginning.
  void _showWhy() => WidgetsBinding.instance.addPostFrameCallback((_) {
    for (final (part, policy) in [
      (_goOn, ScrollPositionAlignmentPolicy.keepVisibleAtEnd),
      (_why, ScrollPositionAlignmentPolicy.keepVisibleAtStart),
    ]) {
      if (part.currentContext case final at?) unawaited(Scrollable.ensureVisible(at, alignmentPolicy: policy));
    }
  });

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_saving) return; // a second tap, or Done on the keyboard, before the button is drawn as off
    setState(() {
      _saving = true;
      _refused = null;
    });
    final refused = await widget.start(_name.text);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _refused = refused;
    });
    if (refused != null) _showWhy();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: StepPage(
      title: "What's your first name?",
      back: _saving ? null : () => Navigator.maybePop(context), // (twice at once would take the first page too)
      children: [
        const Text('It can be a nickname.'),
        TextField(
          controller: _name,
          onChanged: widget.types,
          autofocus: true,
          readOnly: _saving,
          textCapitalization: TextCapitalization.words,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          autofillHints: null, // not left out: that's a field the autofill service is told of
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _start(),
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100), // so that Go on is above the keyboard too
          decoration: InputDecoration(
            labelText: 'First name',
            // (as a widget: an iPhone is told of errorText only once the field is come to again)
            error: switch (_refused) {
              final said? => Wrong(said, key: _why),
              null => null,
            },
          ),
        ),
        FilledButton(key: _goOn, onPressed: _saving ? null : _start, child: const Text('Go on')),
      ],
    ),
  );
}
