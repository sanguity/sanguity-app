import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../look.dart';
import '../lucide.dart';
import '../phone/phone.dart';
import 'over.dart';
import 'page.dart';
import 'question.dart';

/// The privacy policy, where this app has one: scripts/check_privacy_policy.sh says whether an app that's to be released does.
Future<String?> privacyPolicyIn(AssetBundle files) async {
  try {
    return await files.loadString('assets/privacy-policy.md');
  } catch (_) {
    return null; // so there's no way to one either
  }
}

void openPrivacy(BuildContext context, String policy) => _open(context, 'Privacy', written(policy));

void _open(BuildContext context, String title, List<Widget> children) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (context) => StepPage(title: title, back: () => Navigator.maybePop(context), children: children),
  ),
);

/// What the app is, by whose rules it can be used, and the way to say that something in it is wrong.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.phone, required this.engine});
  final Phone phone;

  /// The commit the engine was made from, if it said so. "(draft)" after it: it's no release of the engine (python/main.py).
  final String? engine;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  ({String version, String phone})? _about; // null until the phone has said, or when it doesn't
  String? _policy;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    unawaited(_askPhone());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    unawaited(_findPolicy(DefaultAssetBundle.of(context)));
  }

  Future<void> _askPhone() async {
    try {
      final about = await widget.phone.about();
      if (mounted) setState(() => _about = about);
    } on PhoneFailed {
      return; // the page goes without it
    }
  }

  Future<void> _findPolicy(AssetBundle files) async {
    final policy = await privacyPolicyIn(files);
    if (mounted && policy != null) setState(() => _policy = policy);
  }

  bool get _isTest => widget.engine?.endsWith(' (draft)') ?? false;

  String? get _engine => switch (widget.engine) {
    final engine? when engine.length > 7 => engine.substring(0, 7),
    final engine => engine,
  };

  Future<void> _openLicense() async {
    final files = DefaultAssetBundle.of(context);
    final exception = await files.loadString('LICENSE-EXCEPTION.md'), agpl = await files.loadString('LICENSE');
    if (!mounted) return;
    _open(context, _licenseSaid, [...written(exception), for (final part in _paragraphs(agpl)) Text(part)]);
  }

  void _report() => unawaited(
    openDialog<void>(
      context,
      builder: (_) => _Problem(
        phone: widget.phone,
        details: switch (_about) {
          (:final version, :final phone) =>
            'Sanguity $version${_isTest ? ' (test build)' : ''}${_engine == null ? '' : ', engine $_engine'}\n$phone',
          null => null,
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      if (_about != null || _engine != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_about != null || _isTest)
              Text(
                [if (_about case final about?) 'Version ${about.version}', if (_isTest) 'Test build'].join(' · '),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            if (_engine case final engine?)
              Text(
                'The part that reads and keeps your records: version $engine',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      const Text(
        "Sanguity isn't a medical device. It shows what your records say and doesn't diagnose, treat, cure or prevent "
        'anything. Ask your doctor before you act on it.',
      ),
      const Text(
        'Everything you add stays on this phone, unless you save a backup, an export or a copy of a paper somewhere else.',
      ),
      const Text(
        "It's free software. Its source, the text its programmers write and the app is made from, is at "
        'github.com/sanguity/sanguity-app. Anyone may read it, change it and pass it on.',
      ),
      Group(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            if (_policy case final policy?) ...[
              _Row(Lucide.lock, 'Privacy', () => openPrivacy(context, policy)),
              const Divider(indent: Look.edge, endIndent: Look.edge),
            ],
            _Row(Lucide.fileText, _licenseSaid, _openLicense),
            const Divider(indent: Look.edge, endIndent: Look.edge),
            _Row(Lucide.fileText, 'Licenses of its parts', () => showLicenses(context)),
            const Divider(indent: Look.edge, endIndent: Look.edge),
            _Row(Lucide.triangleAlert, 'Report a problem', _report),
          ],
        ),
      ),
    ],
  );
}

const _licenseSaid = "Sanguity's license";

class _Row extends StatelessWidget {
  const _Row(this.icon, this.said, this.open);
  final Lucide icon;
  final String said;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: LucideIcon(icon),
    title: Text(said),
    trailing: const LucideIcon(Lucide.arrowRight),
    onTap: open,
  );
}

/// Before the page for problems. It fills nothing in there: whoever reports one sees all that's told.
class _Problem extends StatefulWidget {
  const _Problem({required this.phone, required this.details});
  final Phone phone;

  /// All that can be copied: the versions, and the phone's kind.
  final String? details;

  @override
  State<_Problem> createState() => _ProblemState();
}

class _ProblemState extends State<_Problem> {
  String? _said;
  bool _opening = false; // the phone is asked, and may be slow to answer

  Future<void> _copy(String details) async {
    await Clipboard.setData(ClipboardData(text: details));
    if (mounted) setState(() => _said = 'Copied.');
  }

  Future<void> _open() async {
    setState(() => _opening = true);
    String? said;
    try {
      await widget.phone.openIssues();
    } on PhoneFailed catch (e) {
      said = e.said;
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _said = said;
    });
    if (said == null) _close();
  }

  /// Only this dialog: it may have been left by now, and what's on top is then another page.
  void _close() {
    if (ModalRoute.of(context)!.isCurrent) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Question(
    title: 'Report a problem',
    about: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        const Note("Don't put health details in it: anyone can read it."),
        const Text('The page is on GitHub and opens in your browser. You need an account there to write on it.'),
        if (widget.details case final details?) ...[
          const Text('These details help us find the problem:'),
          Text(details),
          OutlinedButton(onPressed: () => _copy(details), child: const Text('Copy these details')),
        ],
        if (_said case final said?) Said(said),
      ],
    ),
    does: 'Open the page',
    yes: _opening ? null : _open,
    no: _opening ? null : _close,
  );
}

/// A text of our own with its few marks (Markdown): headings, lists, quotes, simple tables and paragraphs. The marks inside a
/// line are left out, and a link to another page has its address after it, to be typed: the app opens none. Throws
/// [FormatException] at a mark it doesn't know, as its parts would run together; the tests read the app's own texts with it.
List<Widget> written(String text) {
  final shown = <Widget>[];
  final part = <String>[]; // the lines of what's being read
  Widget Function(String)? kind; // what they become; null is between two parts
  List<String>? columns; // the names of a table's, while in one

  void end() {
    if (kind != null) shown.add(kind!(_plain(part.join('\n'))));
    part.clear();
    kind = columns = null;
  }

  void start(Widget Function(String) as, String line) {
    end();
    kind = as;
    part.add(line);
  }

  final lines = text.trimRight().split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i], bare = line.trim();
    Never refused() => throw FormatException('Line ${i + 1} has a mark the app does not know');
    if (columns case final names?) {
      if (bare.startsWith('|')) {
        final cells = _cells(bare);
        if (cells.length != names.length) refused();
        shown.add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final (at, cell) in cells.indexed) Text(_plain('${names[at]}: $cell'))],
          ),
        );
        continue;
      }
      if (bare.isNotEmpty) refused();
    }
    if (bare.isEmpty) {
      end();
    } else if (RegExp(r'^(```|~~~|=+$|\[[^\]]+\]:|([-*_] *){3,}$)|<[a-zA-Z/!?](?!ttps?://)|!\[|\[\^|\\')
        .hasMatch(bare)) {
      refused();
    } else if (RegExp(r'^#{1,6} +(.*?)[ #]*$').firstMatch(bare) case final heading?) {
      start((plain) => Heading(plain, small: true), heading[1]!);
      end();
    } else if (RegExp(r'^([-*+]|\d+[.)]) +(?!\[[ xX]\] )(.*)$').firstMatch(bare) case final item?) {
      final mark = item[1]!;
      start((plain) => _Item(plain, mark: mark.length == 1 ? '•' : '${mark.substring(0, mark.length - 1)}.'), item[2]!);
    } else if (bare.startsWith('|') && kind == null) {
      final names = _cells(bare), under = i + 1 < lines.length ? _cells(lines[i + 1].trim()) : const <String>[];
      if (under.length != names.length || !under.every(RegExp(r'^:?-+:?$').hasMatch)) refused();
      columns = names;
      i++;
    } else if (bare.contains('|') ||
        RegExp(r'^([-*+]|\d+[.)]) ').hasMatch(bare) ||
        kind == null && line.startsWith('    ')) {
      refused();
    } else {
      final said = bare.replaceFirst(RegExp('^> ?'), '');
      kind ??= Text.new;
      part.add(line.endsWith('  ') ? '$said\n' : said);
    }
  }
  end();
  return shown;
}

/// Of one line of a table.
List<String> _cells(String line) =>
    line.replaceAll(RegExp(r'^\||\|$'), '').split('|').map((cell) => cell.trim()).toList();

/// Without the marks inside its lines. An empty line in it is where one of them was to end.
String _plain(String part) => part
    .replaceAll(RegExp(r'[ \t]*(?<!\n)\n(?!\n)'), ' ')
    .replaceAll(RegExp(r'\s*\n\s*'), '\n')
    .replaceAllMapped(
      RegExp(r'\[([^\]]*)\]\(([^)]*)\)'),
      (link) => link[2]!.startsWith('http') ? '${link[1]} (${link[2]})' : link[1]!,
    )
    .replaceAllMapped(RegExp(r'<(https?://[^>]*)>'), (link) => link[1]!)
    .replaceAll(RegExp(r'\*\*|`'), '')
    .replaceAllMapped(RegExp(r'(?<!\w)([*_])(\S|\S.*?\S)\1(?!\w)'), (it) => it[2]!)
    .replaceAll(RegExp(' +'), ' ')
    .trim();

class _Item extends StatelessWidget {
  const _Item(this.text, {required this.mark});
  final String text;

  /// Before it: its number, or a dot, which a screen reader leaves out.
  final String mark;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      mark == '•' ? const ExcludeSemantics(child: Text('•')) : Text(mark),
      Expanded(child: Text(text)),
    ],
  );
}

/// A license's, without the ends of lines it has inside them.
Iterable<String> _paragraphs(String license) =>
    LicenseEntryWithLineBreaks(const [], license).paragraphs.map((part) => part.text).where((text) => text.isNotEmpty);

bool _added = false;

/// Flutter's own page has the licenses of all that's written in Dart. It doesn't know of the letters and the icons, nor of
/// Python and its packages, whose list the build makes (scripts/licences.py).
void showLicenses(BuildContext context) {
  final files = DefaultAssetBundle.of(context);
  if (!_added) {
    _added = true;
    LicenseRegistry.addLicense(() async* {
      for (final (what, file) in [
        ('Inter (letters)', 'assets/fonts/Inter-OFL.txt'),
        ('Sanguity Serif, made from Source Serif 4 (large headings)', 'assets/fonts/SourceSerif4-OFL.txt'),
        ('Lucide (icons)', 'assets/icons/Lucide-LICENSE.txt'),
      ]) {
        yield LicenseEntryWithLineBreaks([what], await files.loadString(file));
      }
      final String parts;
      try {
        parts = await files.loadString('assets/licences.json', cache: false);
      } catch (_) {
        return; // only where Python isn't packaged either, as in the tests: scripts/check_apk.sh looks for it
      }
      for (final part in jsonDecode(parts) as List) {
        final [names, text] = part as List;
        yield LicenseEntryWithLineBreaks((names as List).cast(), text as String);
      }
    });
  }
  showLicensePage(context: context, applicationName: 'Sanguity');
}
