import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sanguity_app/last_profile.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_asker.dart' show appIs, noFile;
import 'small_phone.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';
const three = [Profile(3, 'Ada'), Profile(1, 'Ben'), Profile(8, long)];
const hint = 'Choose whose records to see';

void main() {
  late Place place;
  late LastProfile last;
  final toPhone = <MethodCall>[];

  /// Each tab is as [body] has it, or says whose tab it is.
  Future<void> show(
    WidgetTester tester, {
    List<Profile> profiles = three,
    List<Widget> actions = const [],
    VoidCallback? addPerson,
    Widget Function(FrameTab, Profile)? body,
  }) async {
    place = Place();
    last = LastProfile(noFile);
    addTearDown(place.dispose);
    addTearDown(last.dispose);
    toPhone.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      toPhone.add(call);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      alone(
        Frame(
          place: place,
          last: last,
          profiles: profiles,
          actions: actions,
          addPerson: addPerson,
          screen: body ?? (tab, profile) => TabBody(tab.said, children: [Text("${profile.name}'s ${tab.name}")]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tab(String said) => find.descendant(of: find.byType(NavigationBar), matching: find.text(said));

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  int left() => toPhone.where((call) => call.method == 'SystemNavigator.pop').length;

  test('the long name is 60 letters', () => expect(long, hasLength(60)));

  testWidgets('five tabs, the Overview first; each shows its own part', (tester) async {
    await show(tester);
    expect(find.text("Ada's overview"), findsOneWidget);
    for (final (said, has) in [
      ('Labs', 'labs'),
      ('Meds', 'meds'),
      ('Timeline', 'timeline'),
      ('More', 'more'),
      ('Overview', 'overview'),
    ]) {
      await tap(tester, tab(said));
      expect(find.textContaining("Ada's "), findsOneWidget);
      expect(find.text("Ada's $has"), findsOneWidget);
    }
  });

  testWidgets('Back: from a tab to the Overview, then out; from a page of More to its list first', (tester) async {
    await show(tester);
    await tap(tester, tab('Labs'));
    await tap(tester, tab('Timeline'));
    await back(tester);
    expect([find.text("Ada's overview").evaluate().length, left()], [1, 0]);
    await back(tester);
    expect(left(), 1);

    place.open(MorePage.lock);
    await tester.pumpAndSettle();
    await back(tester);
    expect([place.tab, place.page, left()], [FrameTab.more, null, 1]);
    await back(tester);
    expect([place.tab, left()], [FrameTab.overview, 1]);
  });

  testWidgets('the phone is told whether Back stays in the app', (tester) async {
    await appIs(AppLifecycleState.resumed);
    await show(tester);
    Object? staysHere() =>
        toPhone.lastWhere((call) => call.method == 'SystemNavigator.setFrameworkHandlesBack').arguments;
    await tap(tester, tab('Labs'));
    expect(staysHere(), isTrue);
    await tap(tester, tab('Overview'));
    expect(staysHere(), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets("a page of More has a way back in the profile's place, also after another tab; More again is its list", (
    tester,
  ) async {
    await show(tester);
    place.open(MorePage.about);
    await tester.pumpAndSettle();
    expect([find.byTooltip('Back').evaluate().length, find.text('Ada').evaluate()], [1, isEmpty]);
    await tap(tester, tab('Labs'));
    expect([find.byTooltip('Back').evaluate(), find.text('Ada').evaluate().length], [isEmpty, 1]);
    await tap(tester, tab('More'));
    expect(place.page, MorePage.about);
    await tap(tester, tab('More'));
    expect([place.tab, place.page], [FrameTab.more, null]);
    place.open(MorePage.about);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Back'));
    expect([place.tab, place.page], [FrameTab.more, null]);
  });

  testWidgets('a tab is as it was left: what was typed, and how far it was scrolled', (tester) async {
    Widget body(FrameTab tab, Profile _) => TabBody(
      tab.said,
      children: [if (tab == FrameTab.labs) const TextField(), for (var i = 0; i < 40; i++) Text('${tab.name} $i')],
    );
    await show(tester, body: body);
    await tap(tester, tab('Labs'));
    await tester.enterText(find.byType(TextField), 'iron');
    await tester.drag(find.text('labs 8'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(find.text('labs 15'));
    await tap(tester, tab('Meds'));
    expect(tester.getTopLeft(find.text('meds 0')).dy, lessThan(200));
    expect(tester.testTextInput.isVisible, isFalse); // the field that isn't there any more has no keyboard
    await tap(tester, tab('Labs'));
    expect(tester.getTopLeft(find.text('labs 15')), at);
    expect(find.text('iron', skipOffstage: false), findsOneWidget);

    // The way to a backup takes the frame's place, and gives it back
    final frame = tester.widget(find.byType(Frame));
    await tester.pumpWidget(alone(const Text('Making your backup…')));
    await tester.pumpWidget(alone(frame));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('labs 15')), at);
  });

  testWidgets("a sideways row leaves its page's place alone, and has its own with a key", (tester) async {
    Widget row(String name, [Key? key]) => SizedBox(
      height: 60,
      child: ListView(
        key: key,
        scrollDirection: Axis.horizontal,
        children: [for (var i = 0; i < 20; i++) SizedBox(width: 100, child: Text('$name $i'))],
      ),
    );
    await show(
      tester,
      body: (tab, _) => TabBody(
        tab.said,
        children: [
          row('plain'),
          row('kept', const PageStorageKey('kept')),
          const TextField(maxLines: 1),
          const SizedBox(height: 2000),
        ],
      ),
    );
    await tester.drag(find.text('kept 2'), const Offset(-250, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('plain 3'), const Offset(-350, 0));
    await tester.pumpAndSettle();
    double at(Finder what) => tester.state<ScrollableState>(what).position.pixels;
    final kept = find.descendant(of: find.byKey(const PageStorageKey('kept')), matching: find.byType(Scrollable));
    final was = at(kept);
    expect(was, greaterThan(100));
    final frame = tester.widget(find.byType(Frame));
    await tester.pumpWidget(alone(const Text('Making your backup…')));
    await tester.pumpWidget(alone(frame));
    await tester.pumpAndSettle();
    expect([at(find.byType(Scrollable).first), at(kept)], [0, was]);
  });

  testWidgets('a screen reader hears each tab, which one shows, and its page as it comes', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    int page(String name) => find.semantics
        .byPredicate(
          (node) => node.label == name && node.flagsCollection.namesRoute && node.flagsCollection.scopesRoute,
        )
        .evaluate()
        .single
        .id;
    final first = page('Overview');
    for (final (index, said) in ['Overview', 'Labs', 'Meds', 'Timeline', 'More'].indexed) {
      final its = find.semantics.byLabel('$said\nTab ${index + 1} of 5');
      expect(its, isSemantics(isButton: true, isSelected: index == 0, hasTapAction: true), reason: said);
    }
    tester.semantics.tap(find.semantics.byLabel('Labs\nTab 2 of 5'));
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('Labs\nTab 2 of 5'), isSemantics(isSelected: true));
    expect(find.semantics.byLabel('Overview\nTab 1 of 5'), isSemantics(isSelected: false));
    expect(page('Labs'), isNot(first));
    expect(find.semantics.byLabel("Ada's overview"), findsNothing); // what isn't seen isn't read
    semantics.dispose();
  });

  testWidgets('one profile: the list has them too, and the way to another person', (tester) async {
    final semantics = tester.ensureSemantics();
    var asked = 0;
    await show(tester, profiles: [three.first], addPerson: () => asked++);
    expect(find.semantics.byHint(hint), isSemantics(label: 'Ada', isButton: true, hasTapAction: true));
    await tap(tester, find.text('Ada'));
    expect([find.text('Whose records?'), find.text(addPersonSaid)], everyElement(findsOneWidget));
    await tap(tester, find.text('Ada').last);
    expect([find.text("Ada's overview").evaluate().length, asked], [1, 0]);
    await tap(tester, find.text('Ada'));
    await tap(tester, find.text(addPersonSaid));
    expect([asked, find.text('Whose records?').evaluate(), last.id], [1, isEmpty, three.first.id]);
    semantics.dispose();
  });

  testWidgets('three profiles: the first; another is chosen from the list, and every tab is theirs', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    await tap(tester, tab('Labs'));
    expect(find.semantics.byHint(hint), isSemantics(label: 'Ada', isButton: true, hasTapAction: true));
    await tap(tester, find.text('Ada'));
    expect(find.text('Whose records?'), findsOneWidget);
    for (final Profile(:name) in three) {
      expect(find.semantics.byLabel(name), isSemantics(isSelected: name == 'Ada', hasTapAction: true), reason: name);
    }
    await tap(tester, find.text('Ben'));
    expect([find.text("Ben's labs").evaluate().length, last.id, place.tab], [1, 1, FrameTab.labs]);
    await tap(tester, tab('Overview'));
    expect(find.text("Ben's overview"), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('after a switch nothing of the one before shows, nor comes late; back again, nothing of the other', (
    tester,
  ) async {
    final answers = <String, Completer<String>>{};
    await show(
      tester,
      profiles: three.take(2).toList(),
      body: (tab, profile) => tab == FrameTab.labs
          ? _Loads(profile.name, (name) => (answers[name] = Completer()).future)
          : TabBody(tab.said, children: const []),
    );
    Future<void> switchTo(String name) async {
      await tap(tester, find.byType(Avatar));
      await tap(tester, find.widgetWithText(ListTile, name));
    }

    double scrolled() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    await tap(tester, tab('Labs'));
    await tester.enterText(find.byType(TextField), 'iron');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(scrolled(), greaterThan(100));
    final late = answers['Ada']!;

    await switchTo('Ben');
    expect([find.text('iron', skipOffstage: false).evaluate(), scrolled()], [isEmpty, 0]);
    late.complete("Ada's result");
    await tester.pumpAndSettle();
    expect(find.text("Ada's result", skipOffstage: false), findsNothing);
    answers['Ben']!.complete("Ben's result");
    await tester.pumpAndSettle();
    expect(find.text("Ben's result", skipOffstage: false), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zinc');

    await switchTo('Ada');
    expect(find.textContaining(RegExp("Ben's result|zinc|iron"), skipOffstage: false), findsNothing);
    answers['Ada']!.complete("Ada's result");
    await tester.pumpAndSettle();
    expect(find.text("Ada's result", skipOffstage: false), findsOneWidget);
  });

  testWidgets('the same number, but another person: nothing of the tabs before', (tester) async {
    final answers = [Completer<String>(), Completer<String>()];
    var asked = 0;
    Widget body(FrameTab tab, Profile profile) => _Loads(profile.name, (_) => answers[asked++].future);
    await show(tester, profiles: const [Profile(1, 'Ada', person: 1)], body: body);
    answers[0].complete("Ada's result");
    await tester.pumpAndSettle();
    Future<void> now(Profile profile) async {
      await tester.pumpWidget(alone(Frame(place: place, last: last, profiles: [profile], screen: body)));
      await tester.pumpAndSettle();
    }

    await now(const Profile(1, 'Ada Lee', person: 1));
    expect([find.text("Ada's result").evaluate().length, asked], [1, 1]);
    await now(const Profile(1, 'Cleo', person: 2));
    expect([find.text("Ada's result", skipOffstage: false).evaluate(), asked], [isEmpty, 2]);
  });

  testWidgets('a tab is made when it first shows, and kept; at a switch only the one that shows is made', (
    tester,
  ) async {
    final made = <String>[];
    await show(
      tester,
      body: (tab, profile) => _Loads('${profile.name} ${tab.name}', (what) {
        made.add(what);
        return Future.value('');
      }),
    );
    expect(made, ['Ada overview']);
    await tap(tester, tab('Labs'));
    await tap(tester, tab('Overview'));
    await tap(tester, tab('Labs'));
    expect(made, ['Ada overview', 'Ada labs']);
    last.choose(1);
    await tester.pumpAndSettle();
    expect(made.skip(2), ['Ben labs']);
  });

  testWidgets('afresh, for other records: the Overview, and no tab is scrolled', (tester) async {
    await show(
      tester,
      body: (tab, _) => TabBody(tab.said, children: [for (var i = 0; i < 40; i++) Text('${tab.name} $i')]),
    );
    await tap(tester, tab('Labs'));
    await tester.drag(find.text('labs 8'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final frame = tester.widget(find.byType(Frame));
    await tester.pumpWidget(alone(const Text('Choose your backup')));
    place
      ..open(MorePage.lock)
      ..startAfresh();
    expect([place.tab, place.page], [FrameTab.overview, null]);
    await tester.pumpWidget(alone(frame));
    await tap(tester, tab('Labs'));
    expect(tester.getTopLeft(find.text('labs 0')).dy, inInclusiveRange(0, 200));
  });

  /// A page about one lab of [whose], over Labs.
  Future<void> openLab(WidgetTester tester, [Profile whose = const Profile(3, 'Ada')]) async {
    place.show(FrameTab.labs);
    await tester.pumpAndSettle();
    unawaited(
      RecordPage.open(
        tester.element(find.byType(TabBody)),
        profile: whose,
        title: 'Ferritin',
        body: (profile) => Text('Of ${profile.id}, ${profile.name}'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("a record's page is over the tabs: whose it is, what it's about, and a way back to where it was", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    for (final goBack in [() => tap(tester, find.byTooltip('Back')), () => back(tester)]) {
      await openLab(tester);
      expect([find.text('Ada').evaluate().length, find.text('Of 3, Ada').evaluate().length], [1, 1]);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.semantics.byHint(hint), findsNothing); // another is chosen from the tabs
      expect(
        find.semantics.byPredicate((node) => node.label == 'Ferritin' && node.flagsCollection.namesRoute),
        findsOneWidget,
      );
      await goBack();
      expect([find.text('Ferritin').evaluate(), find.text("Ada's labs").evaluate().length], [isEmpty, 1]);
      expect([place.tab, left()], [FrameTab.labs, 0]);
    }
    semantics.dispose();
  });

  testWidgets("a record's page: an iPhone's swipe from the edge closes it", (tester) async {
    await show(tester);
    await openLab(tester);
    await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect([find.text('Ferritin').evaluate(), find.text("Ada's labs").evaluate().length], [isEmpty, 1]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets("a page of More's: an iPhone's swipe from the edge goes back to the list, one from elsewhere doesn't", (
    tester,
  ) async {
    await show(tester);
    for (final page in MorePage.values) {
      place.open(page);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(120, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(place.page, page);
      await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect([place.tab, place.page], [FrameTab.more, null], reason: page.said);
    }
    await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(place.tab, FrameTab.more); // its list is a tab
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the list closed without choosing: the same one', (tester) async {
    await show(tester);
    await tap(tester, find.text('Ada'));
    await tester.tapAt(const Offset(20, 60));
    await tester.pumpAndSettle();
    expect([find.text('Whose records?').evaluate(), last.id], [isEmpty, null]);
    expect(find.text("Ada's overview"), findsOneWidget);
  });

  testWidgets("the last one isn't there any more: the first", (tester) async {
    await show(tester);
    last.choose(99);
    await tester.pumpAndSettle();
    expect(find.text("Ada's overview"), findsOneWidget);
  });

  testWidgets('at the end of the top there is only what is given', (tester) async {
    await show(tester);
    expect(find.descendant(of: find.byType(Frame), matching: find.byType(IconButton)), findsNothing);
    await show(tester, actions: [const TextButton(onPressed: null, child: Text('Find'))]);
    expect(tester.getCenter(find.text('Find')).dx, greaterThan(tester.getCenter(find.text('Ada')).dx));
  });

  for (final tab in FrameTab.values) {
    everyoneCanUse(
      'three profiles, the long name, ${tab.said}',
      last: "$long's ${tab.name}",
      cut: long,
      show: (tester) async {
        await show(tester);
        last.choose(8);
        place.show(tab);
      },
    );
  }
  everyoneCanUse(
    'the list of profiles',
    last: long,
    show: (tester) async {
      await show(tester);
      await tap(tester, find.text('Ada'));
    },
  );
  everyoneCanUse(
    "a record's page, the long name",
    last: 'Of 8, $long',
    cut: long,
    show: (tester) async {
      await show(tester);
      await openLab(tester, three.last);
    },
  );
  everyoneCanUse(
    'a tab with nothing yet',
    last: 'Medications',
    show: (tester) => show(tester, body: (_, _) => const NothingYet('Medications')),
  );

  group('with the real letters', () {
    setUpAll(realLetters);
    for (final text in [1.0, 2.0]) {
      testWidgets("on a small phone each tab's name is on one line, text at ${text * 100}%", (tester) async {
        smallPhone(tester, text: text);
        await show(tester);
        for (final each in FrameTab.values) {
          place.show(each);
          await tester.pumpAndSettle();
          for (final said in FrameTab.values.map((it) => it.said)) {
            expect(tester.getSize(tab(said)).height, lessThan(20), reason: said);
          }
        }
        expect(Look.light.theme.textTheme.bodyMedium!.fontFamily, 'Inter');
      });
    }
  });
}

/// As a screen that asks the engine once, when it's made.
class _Loads extends StatefulWidget {
  const _Loads(this.what, this.ask);
  final String what;
  final Future<String> Function(String what) ask;

  @override
  State<_Loads> createState() => _LoadsState();
}

class _LoadsState extends State<_Loads> {
  String _said = '';

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.ask(widget.what).then((said) {
        if (mounted) setState(() => _said = said);
      }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      TabBody('Labs', children: [const TextField(), Text(_said), const SizedBox(height: 2000)]);
}
