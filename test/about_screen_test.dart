import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/phone/phone.dart';
import 'package:sanguity_app/screens/about_screen.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_phone.dart';
import 'small_phone.dart';

const engine = 'c7ae1fccd262f76e9a994cb4077ba1e7b5ddde8e';
const policy = '''
# Privacy policy

Your records stay on
this phone.

## What it asks

- The phone's **lock**.
- Nothing else. See [the source](https://example.org/a).
''';

void main() {
  late FakePhone phone;
  final copied = <String>[];
  setUp(() {
    phone = FakePhone();
    copied.clear();
  });

  /// The page, in an app whose own files are the real ones, but for [files]; null is a file that isn't there.
  Future<void> show(WidgetTester tester, {String? version = engine, Map<String, String?> files = const {}}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      alone(
        DefaultAssetBundle(
          bundle: _Files({'assets/privacy-policy.md': null, ...files}),
          child: Scaffold(
            body: TabBody(
              'About',
              children: [AboutScreen(phone: phone, engine: version)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  bool has(String text) => find.textContaining(text).evaluate().isNotEmpty;

  testWidgets('what it is: the versions, no medical device, and where its source is', (tester) async {
    await show(tester);
    for (final text in [
      'Version 1.2.3',
      'The part that reads and keeps your records: version c7ae1fc',
      'Everything you add stays on this phone, unless you save a backup, an export or a copy of a document somewhere else.',
      "Sanguity isn't a medical device. It shows what your records say and doesn't diagnose, treat, cure or prevent "
          'anything. Ask your doctor before you act on it.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(has('github.com/sanguity/sanguity-app'), isTrue);
    expect(has('Test build'), isFalse);
  });

  testWidgets("an engine that's a draft makes it a test build, beside its version and in what's copied", (
    tester,
  ) async {
    await show(tester, version: '$engine (draft)');
    expect(find.text('Version 1.2.3 · Test build'), findsOneWidget);
    expect(find.text('The part that reads and keeps your records: version c7ae1fc'), findsOneWidget);
    await tap(tester, 'Report a problem');
    expect(has('Sanguity 1.2.3 (test build), engine c7ae1fc'), isTrue);
  });

  testWidgets("a test build whose phone doesn't say its version says so too", (tester) async {
    phone.aboutFails = true;
    await show(tester, version: '$engine (draft)');
    expect(find.text('Test build'), findsOneWidget);
  });

  testWidgets('a phone or an engine that does not say its version: no line about it, and the rest is there', (
    tester,
  ) async {
    phone.aboutFails = true;
    await show(tester, version: null);
    expect([has('Version'), has('The part that reads'), has("isn't a medical device")], [false, false, true]);
  });

  testWidgets('no privacy policy in the app: no way to one', (tester) async {
    await show(tester);
    expect(find.text('Privacy'), findsNothing);
  });

  testWidgets('a privacy policy in the app: all its words, without its marks', (tester) async {
    await show(tester, files: {'assets/privacy-policy.md': policy});
    await tap(tester, 'Privacy');
    for (final text in [
      'Privacy policy',
      'Your records stay on this phone.',
      'What it asks',
      "The phone's lock.",
      'Nothing else. See the source (https://example.org/a).',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets("the app's own license: the exception, and all of the AGPL", (tester) async {
    await show(tester);
    await tap(tester, "Sanguity's license");
    expect(has('App store exception'), isTrue);
    expect(has('The copyright holders of this program give you permission to convey it, in object code form'), isTrue);
    expect(has('GNU AFFERO GENERAL PUBLIC LICENSE'), isTrue);
    expect(has('13. Remote Network Interaction'), isTrue);
    expect(has('https://www.gnu.org/licenses/'), isTrue); // near its end
  });

  /// They're read from files, and by another isolate, for which a test's own clock doesn't wait.
  Future<void> comes(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 100 && what.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(what, findsWidgets);
    await tester.pumpAndSettle();
  }

  testWidgets("the licenses of its parts: the letters', the icons', and those gathered as the app was made", (
    tester,
  ) async {
    final gathered = {
      'assets/licences.json': jsonEncode([
        [
          ['A part (Python)', 'Another part (Rust)'],
          'Copyright Somebody of the parts',
        ],
      ]),
    };
    for (final (what, says) in [
      ('A part (Python)', 'Somebody of the parts'),
      ('Another part (Rust)', 'Somebody of the parts'),
      ('Inter (letters)', 'The Inter Project Authors'),
      ('Sanguity Serif, made from Source Serif 4 (large headings)', 'Reserved Font Name ‘Source’'),
      ('Lucide (icons)', 'Cole Bemis'),
    ]) {
      await show(tester, files: gathered);
      await tester.ensureVisible(find.text('Licenses of its parts'));
      await tester.tap(find.text('Licenses of its parts'));
      await tester.pump();
      await comes(tester, find.descendant(of: find.byType(LicensePage), matching: find.byType(ListTile)));
      await tester.scrollUntilVisible(find.text(what), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text(what), findsOneWidget); // once, however often the page was opened
      await tester.tap(find.text(what));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining(says), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a problem: first that anyone can read it, then the page; nothing is copied or opened by itself', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'Report a problem');
    expect(has("Don't put health details in it: anyone can read it."), isTrue);
    expect([copied, phone.issuesOpened], [isEmpty, 0]);
    await tap(tester, 'Open the page');
    expect([phone.issuesOpened, copied], [1, isEmpty]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets("what can be copied for it: the versions and the phone's kind, as shown, and nothing else", (
    tester,
  ) async {
    await show(tester);
    await tap(tester, 'Report a problem');
    const details = 'Sanguity 1.2.3, engine c7ae1fc\nGoogle Pixel 7, Android 15';
    expect(find.text(details), findsOneWidget);
    await tap(tester, 'Copy these details');
    expect(copied, [details]);
    expect(find.text('Copied.'), findsOneWidget);
  });

  testWidgets('a phone that does not say what it is: a problem can be reported, with nothing to copy', (tester) async {
    phone.aboutFails = true;
    await show(tester);
    await tap(tester, 'Report a problem');
    expect(find.text('Copy these details'), findsNothing);
    await tap(tester, 'Open the page');
    expect(phone.issuesOpened, 1);
  });

  testWidgets('a phone without a browser: it says where the page is', (tester) async {
    phone.browserFails = true;
    await show(tester);
    await tap(tester, 'Report a problem');
    await tap(tester, 'Open the page');
    expect(find.text(issuesSaid), findsOneWidget);
  });

  for (final again in ['Open the page', 'Cancel']) {
    testWidgets('a phone slow to open its browser, and a second tap on "$again": only the dialog closes', (
      tester,
    ) async {
      phone.browserComes = Completer();
      await show(tester);
      await tap(tester, 'Report a problem');
      await tap(tester, 'Open the page');
      for (final said in ['Open the page', 'Cancel']) {
        expect(tester.widget<TextButton>(find.widgetWithText(TextButton, said)).onPressed, isNull, reason: said);
      }
      await tester.tap(find.text(again));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      phone.browserComes!.complete();
      await tester.pumpAndSettle();
      expect(phone.issuesOpened, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Report a problem'), findsOneWidget); // the page under it is still there
    });
  }

  testWidgets('a dialog left while the browser was slow to come: its answer closes nothing else', (tester) async {
    phone.browserComes = Completer();
    await show(tester);
    await tap(tester, 'Report a problem');
    await tap(tester, 'Open the page');
    await tester.tapAt(const Offset(2, 2)); // beside it
    await tester.pump();
    phone.browserComes!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Report a problem'), findsOneWidget);
  });

  testWidgets('a phone slow to say it has no browser: the buttons are there again', (tester) async {
    phone
      ..browserComes = Completer()
      ..browserFails = true;
    await show(tester);
    await tap(tester, 'Report a problem');
    await tap(tester, 'Open the page');
    phone.browserComes!.complete();
    await tester.pumpAndSettle();
    expect(find.text(issuesSaid), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a text with every mark it knows: each part on its own, none run together', (tester) async {
    Future<List<String>> shown(String text) async {
      await tester.pumpWidget(alone(Scaffold(body: ListView(children: written(text)))));
      return [for (final it in tester.widgetList<Text>(find.byWidgetPredicate((it) => it is Text))) it.data!];
    }

    expect(await shown('# One\nTwo\nthree\n\n## Four ##\n> five\n> six\n'), ['One', 'Two three', 'Four', 'five six']);
    expect(await shown('Things:\n- one\n* two\n  goes on\n+ three\n  - four\n'), [
      'Things:',
      for (final it in ['one', 'two goes on', 'three', 'four']) ...['•', it],
    ]);
    expect(await shown('1. one\n2) two\n\nAfter'), ['1.', 'one', '2.', 'two', 'After']);
    expect(await shown('One  \ntwo'), ['One\ntwo']);
    expect(
      await shown(
        '| What | Where |\n|:---|---:|\n| The records | **On** the phone |\n| A backup | Your choice |\n\nEnd',
      ),
      ['What: The records', 'Where: On the phone', 'What: A backup', 'Where: Your choice', 'End'],
    );
    expect(await shown('_One_ *two* **three** `four` a_b_c 2 * 3 [five](LICENSE) <https://a.example/>'), [
      'One two three four a_b_c 2 * 3 five https://a.example/',
    ]);
  });

  test('a text with a mark it does not know is refused, not run together', () {
    for (final text in [
      '```\ncode\n```',
      '~~~\ncode',
      'Words\n\n    code',
      '<b>One</b>',
      'One <!-- two -->',
      '![A picture](a.png)',
      'Title\n=====',
      'Title\n---',
      '***',
      '[a]: https://a.example',
      'Words[^1]',
      '| A | B |\n| no line under it | c |',
      '| A | B |\n|---|---|\n| only one |',
      'A | B\n---|---\nc | d',
      '- [ ] to do',
    ]) {
      expect(() => written(text), throwsFormatException, reason: text);
    }
  });

  test("the app's own texts have no mark it does not know", () {
    for (final file in ['LICENSE-EXCEPTION.md', 'assets/privacy-policy.md'].map(File.new)) {
      if (file.existsSync()) expect(written(file.readAsStringSync()), isNotEmpty, reason: file.path);
    }
  });

  test('both phones report a fault at the same one page, and open no other but those about tests', () {
    for (final file in [
      'android/app/src/main/kotlin/com/sanguity/app/MainActivity.kt',
      'ios/Runner/AppDelegate.swift',
    ]) {
      final addresses = RegExp(r'https?://[^"]*').allMatches(File(file).readAsStringSync()).map((found) => found[0]);
      expect(addresses, unorderedEquals([testPages, 'https://github.com/sanguity/sanguity-app/issues']), reason: file);
    }
  });

  everyoneCanUse('About', last: 'Report a problem', show: show);
  everyoneCanUse(
    'the privacy policy',
    last: "The phone's lock.",
    show: (tester) async {
      await show(tester, files: {'assets/privacy-policy.md': policy});
      await tap(tester, 'Privacy');
    },
  );
  everyoneCanUse(
    "the app's license",
    last: 'App store exception',
    show: (tester) async {
      await show(tester);
      await tap(tester, "Sanguity's license");
    },
  );
  everyoneCanUse(
    'reporting a problem',
    last: issuesSaid,
    show: (tester) async {
      phone.browserFails = true;
      await show(tester);
      await tap(tester, 'Report a problem');
      await tap(tester, 'Copy these details');
      await tap(tester, 'Open the page');
    },
  );
}

/// The app's own files, with others in the place of some.
class _Files extends CachingAssetBundle {
  _Files(this.instead);
  final Map<String, String?> instead;

  @override
  Future<ByteData> load(String key) async {
    if (!instead.containsKey(key)) return rootBundle.load(key);
    final text = instead[key] ?? (throw FlutterError('There is no $key'));
    return ByteData.sublistView(utf8.encode(text));
  }
}
