import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:sanguity_app/last_profile.dart';
import 'package:sanguity_app/lock/lock.dart';
import 'package:sanguity_app/look.dart';
import 'package:sanguity_app/opening.dart' show Profile;
import 'package:sanguity_app/screens/frame.dart';
import 'package:sanguity_app/screens/page.dart';

import 'fake_asker.dart';
import 'small_phone.dart';
import 'ways.dart';

const long = 'Bartholomew-Featherstonehaugh Wolfeschlegelsteinhausenberger';
const three = [Profile(3, 'Ada'), Profile(1, 'Ben'), Profile(8, long)];
String saysWhose(String name) => '$name, whose records these are. Opens people and settings.';

/// "labs", "today".
String nameOf(Spot spot) => (spot as Enum).name;

void main() {
  late Place place;
  late LastProfile last;
  late Lock lock;
  var added = 0;
  final theirs = <String>[];
  final toPhone = <MethodCall>[];

  /// Each tab is as [body] has it, or says whose tab it is.
  Future<void> show(
    WidgetTester tester, {
    List<Profile> profiles = three,
    VoidCallback? addPerson,
    Widget Function(Spot, Profile)? body,
  }) async {
    place = Place();
    last = LastProfile(noFile);
    addTearDown(place.dispose);
    addTearDown(last.dispose);
    toPhone.clear();
    added = 0;
    theirs.clear();
    await appIs(AppLifecycleState.resumed);
    lock = newLock();
    await lock.start(needed: false);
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
          lock: lock,
          add: () => added++,
          openTheirs: (page, profile) => theirs.add('${profile.name} ${page.name}'),
          addPerson: addPerson,
          screen: body ?? (spot, profile) => TabBody(spot.said, children: [Text("${profile.name}'s ${nameOf(spot)}")]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  /// To a part, as the screens' own ways do.
  Future<void> goTo(WidgetTester tester, Spot spot) async {
    switch (spot) {
      case FrameTab.today:
        place.show(FrameTab.today);
      case FrameTab.records:
        place.open(null);
      case final RecordsPage page:
        place.open(page);
      case final MorePage page:
        place.openSettings(page);
    }
    await tester.pumpAndSettle();
  }

  final everySpot = <Spot>[...FrameTab.values, ...RecordsPage.values, ...MorePage.values];

  int left() => toPhone.where((call) => call.method == 'SystemNavigator.pop').length;

  test('the long name is 60 letters', () => expect(long, hasLength(60)));

  testWidgets('two places, Today first; each page of Records and each behind the initial shows its own part', (
    tester,
  ) async {
    await show(tester);
    expect(find.text("Ada's today"), findsOneWidget);
    await tap(tester, foot('Records'));
    expect(find.text("Ada's records"), findsOneWidget);
    for (final spot in everySpot) {
      await goTo(tester, spot);
      expect(find.textContaining("Ada's "), findsOneWidget);
      expect(find.text("Ada's ${nameOf(spot)}"), findsOneWidget);
    }
  });

  testWidgets('"+" is between them, and does what it does', (tester) async {
    await show(tester);
    await tap(tester, plus);
    expect(added, 1);
    final at = [foot('Today'), plus, foot('Records')].map((it) => tester.getCenter(it).dx).toList();
    expect(at, [...at]..sort());
  });

  testWidgets('Back: from a page to Records, from Records to Today, then out', (tester) async {
    await show(tester);
    for (final page in RecordsPage.values) {
      await goTo(tester, page);
      await back(tester);
      expect([place.spot, left()], [FrameTab.records, 0], reason: page.said);
      await back(tester);
      expect([place.spot, find.text("Ada's today").evaluate().length, left()], [FrameTab.today, 1, 0]);
    }
    await back(tester);
    expect(left(), 1);
  });

  testWidgets('Back: from a search to where it was opened, and from one of the app\'s own pages too', (tester) async {
    await show(tester);
    for (final from in <Spot>[FrameTab.records, RecordsPage.timeline, RecordsPage.labs]) {
      await goTo(tester, from);
      place.search();
      await tester.pumpAndSettle();
      expect([place.spot, place.searches], [RecordsPage.timeline, true]);
      await back(tester);
      expect([place.spot, place.searches, left()], [from, false, 0]);
    }
    for (final from in <Spot>[...FrameTab.values, ...RecordsPage.values]) {
      await goTo(tester, from);
      await goTo(tester, MorePage.backups);
      await back(tester);
      expect([place.spot, left()], [from, 0]);
    }
  });

  testWidgets('the phone is told whether Back stays in the app', (tester) async {
    await appIs(AppLifecycleState.resumed);
    await show(tester);
    Object? staysHere() =>
        toPhone.lastWhere((call) => call.method == 'SystemNavigator.setFrameworkHandlesBack').arguments;
    for (final spot in everySpot.skip(1)) {
      await goTo(tester, spot);
      expect(staysHere(), isTrue, reason: spot.said);
      place.startAfresh();
      await tester.pumpAndSettle();
      expect(staysHere(), isFalse);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets("one of the app's own pages has a way back in the initial's place, and no bar at the foot", (
    tester,
  ) async {
    await show(tester);
    await goTo(tester, RecordsPage.labs);
    for (final page in MorePage.values) {
      await goTo(tester, page);
      expect(
        [
          find.byTooltip('Back').evaluate().length,
          find.byType(PersonButton).evaluate(),
          find.byType(FootBar).evaluate(),
        ],
        [1, isEmpty, isEmpty],
      );
      expect(find.text('Ada').evaluate().length, page == MorePage.added ? 1 : 0); // what they added is theirs
      await tap(tester, find.byTooltip('Back'));
      expect([place.spot, find.byType(FootBar).evaluate().length], [RecordsPage.labs, 1]);
    }
  });

  testWidgets('Records comes back with the page that was open; a second tap leads to Records itself', (tester) async {
    await show(tester);
    await goTo(tester, RecordsPage.meds);
    await tap(tester, foot('Today'));
    expect(place.spot, FrameTab.today);
    await tap(tester, foot('Records'));
    expect(find.text("Ada's meds"), findsOneWidget);
    await tap(tester, foot('Records'));
    expect(find.text("Ada's records"), findsOneWidget);
    await goTo(tester, RecordsPage.meds);
    await tap(tester, find.byTooltip('Back'));
    expect(place.spot, FrameTab.records);
  });

  testWidgets('there is no bar at the foot while there is a keyboard', (tester) async {
    await show(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect([foot('Today').evaluate(), plus.evaluate()], [isEmpty, isEmpty]);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(foot('Today'), findsOneWidget);
  });

  testWidgets('a page comes over Records at once where the phone asks for less motion, and slides otherwise', (
    tester,
  ) async {
    await show(tester);
    await tap(tester, foot('Records'));
    place.open(RecordsPage.labs);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final onItsWay = tester.getCenter(find.text("Ada's labs")).dx;
    await tester.pumpAndSettle();
    final middle = tester.getCenter(find.text("Ada's labs")).dx;
    expect(onItsWay, greaterThan(middle + 1));
    for (final its in const [
      FakeAccessibilityFeatures(disableAnimations: true),
      FakeAccessibilityFeatures(reduceMotion: true),
    ]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue = its;
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpAndSettle();
      for (final (spot, name) in [
        (null, 'records'),
        (RecordsPage.labs, 'labs'),
        (null, 'records'),
        (RecordsPage.meds, 'meds'),
      ]) {
        place.open(spot);
        await tester.pump();
        final at = tester.getCenter(find.text("Ada's $name"));
        expect([at.dx, find.textContaining("Ada's ").evaluate().length], [closeTo(middle, 0.5), 1]);
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.getCenter(find.text("Ada's $name")), at);
      }
    }
  });

  testWidgets('what is on its way out takes no tap', (tester) async {
    final taps = <String>[];
    await show(
      tester,
      body: (spot, _) => SizedBox.expand(
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps.add(nameOf(spot))),
      ),
    );
    await goTo(tester, RecordsPage.labs);
    place.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(600, 300));
    await tester.pumpAndSettle();
    expect(taps, isNot(contains('labs')));
  });

  testWidgets('a tab is as it was left: what was typed, and how far it was scrolled', (tester) async {
    Widget body(Spot tab, Profile _) => TabBody(
      tab.said,
      children: [
        if (tab == RecordsPage.labs) const TextField(),
        for (var i = 0; i < 40; i++) Text('${nameOf(tab)} $i'),
      ],
    );
    await show(tester, body: body);
    await goTo(tester, RecordsPage.labs);
    await tester.enterText(find.byType(TextField), 'iron');
    await tester.drag(find.text('labs 8'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(find.text('labs 15'));
    await goTo(tester, RecordsPage.meds);
    expect(tester.getTopLeft(find.text('meds 0')).dy, lessThan(200));
    expect(tester.testTextInput.isVisible, isFalse); // the field that isn't there any more has no keyboard
    await goTo(tester, RecordsPage.labs);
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

  testWidgets('a screen reader hears both places, which one shows, and its page as it comes', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    int page(String name) => find.semantics
        .byPredicate(
          (node) => node.label == name && node.flagsCollection.namesRoute && node.flagsCollection.scopesRoute,
        )
        .evaluate()
        .single
        .id;
    final first = page('Today');
    void says(String on) {
      for (final said in ['Today', 'Records']) {
        final its = find.semantics.byPredicate((node) => node.label == said && node.flagsCollection.isButton);
        expect(its, isSemantics(isButton: true, isSelected: said == on, hasTapAction: true), reason: said);
      }
    }

    says('Today');
    expect(find.semantics.byPredicate((node) => node.tooltip == 'Add something'), isSemantics(isButton: true));
    tester.semantics.tap(
      find.semantics.byPredicate((node) => node.label == 'Records' && node.flagsCollection.isButton),
    );
    await tester.pumpAndSettle();
    says('Records');
    expect(page('Records'), isNot(first));
    await goTo(tester, RecordsPage.labs);
    says('Records');
    page('Labs');
    expect(find.semantics.byLabel("Ada's today"), findsNothing); // what isn't seen isn't read
    semantics.dispose();
  });

  testWidgets('after a switch nothing of the one before shows, nor comes late; back again, nothing of the other', (
    tester,
  ) async {
    final answers = <String, Completer<String>>{};
    await show(
      tester,
      profiles: three.take(2).toList(),
      body: (tab, profile) => tab == RecordsPage.labs
          ? _Loads(profile.name, (name) => (answers[name] = Completer()).future)
          : TabBody(tab.said, children: const []),
    );
    Future<void> switchTo(String name) async {
      await tap(tester, find.byType(PersonButton));
      await tap(tester, find.widgetWithText(ListTile, name));
    }

    double scrolled() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    await goTo(tester, RecordsPage.labs);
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
    expect(scrolled(), 0); // nor is it as she left it
    expect(find.textContaining(RegExp("Ben's result|zinc|iron"), skipOffstage: false), findsNothing);
    answers['Ada']!.complete("Ada's result");
    await tester.pumpAndSettle();
    expect(find.text("Ada's result", skipOffstage: false), findsOneWidget);
  });

  testWidgets('the same number, but another person: nothing of the tabs before', (tester) async {
    final answers = [Completer<String>(), Completer<String>()];
    var asked = 0;
    Widget body(Spot tab, Profile profile) => _Loads(profile.name, (_) => answers[asked++].future);
    await show(tester, profiles: const [Profile(1, 'Ada', person: 1)], body: body);
    answers[0].complete("Ada's result");
    await tester.pumpAndSettle();
    Future<void> now(Profile profile) async {
      await tester.pumpWidget(alone(Frame(place: place, last: last, lock: lock, profiles: [profile], screen: body)));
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
      body: (tab, profile) => _Loads('${profile.name} ${nameOf(tab)}', (what) {
        made.add(what);
        return Future.value('');
      }),
    );
    expect(made, ['Ada today']);
    await goTo(tester, RecordsPage.labs);
    await goTo(tester, FrameTab.today);
    await goTo(tester, RecordsPage.labs);
    expect(made, ['Ada today', 'Ada labs']);
    last.choose(1);
    await tester.pumpAndSettle();
    expect(made.skip(2), ['Ben labs']);
  });

  testWidgets('afresh, for other records: Today, and no tab is scrolled', (tester) async {
    await show(
      tester,
      body: (tab, _) => TabBody(tab.said, children: [for (var i = 0; i < 40; i++) Text('${nameOf(tab)} $i')]),
    );
    await goTo(tester, RecordsPage.labs);
    await tester.drag(find.text('labs 8'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final frame = tester.widget(find.byType(Frame));
    await tester.pumpWidget(alone(const Text('Choose your backup')));
    place
      ..openSettings(MorePage.lock)
      ..startAfresh();
    expect([place.spot, place.page], [FrameTab.today, null]);
    await tester.pumpWidget(alone(frame));
    await goTo(tester, RecordsPage.labs);
    expect(tester.getTopLeft(find.text('labs 0')).dy, inInclusiveRange(0, 200));
  });

  /// A page about one lab of [whose], over Labs.
  Future<void> openLab(WidgetTester tester, [Profile whose = const Profile(3, 'Ada')]) async {
    place.open(RecordsPage.labs);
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
      expect(find.byType(FootBar), findsNothing);
      expect(find.byType(PersonButton), findsNothing); // another is chosen from the two places
      expect(
        find.semantics.byPredicate((node) => node.label == 'Ferritin' && node.flagsCollection.namesRoute),
        findsOneWidget,
      );
      await goBack();
      expect([find.text('Ferritin').evaluate(), find.text("Ada's labs").evaluate().length], [isEmpty, 1]);
      expect([place.spot, left()], [RecordsPage.labs, 0]);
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

  testWidgets("an iPhone's swipe from the edge goes back from what's no route, one from elsewhere doesn't", (
    tester,
  ) async {
    await show(tester);
    for (final (from, to) in <(Spot, Spot)>[
      for (final page in RecordsPage.values) (page, FrameTab.records),
      for (final page in MorePage.values) (page, FrameTab.records),
    ]) {
      await goTo(tester, FrameTab.records);
      await goTo(tester, from);
      await tester.dragFrom(const Offset(120, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(place.spot, from);
      await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(place.spot, to, reason: from.said);
    }
    await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(place.spot, FrameTab.records); // it's one of the two places
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets("over a page of Records, an iPhone's swipe with something unsaved asks, and both stay", (tester) async {
    final pages = OpenPages();
    place = Place();
    last = LastProfile(noFile);
    addTearDown(place.dispose);
    addTearDown(last.dispose);
    await appIs(AppLifecycleState.resumed);
    lock = newLock();
    await lock.start(needed: false);
    await tester.pumpWidget(
      MaterialApp(
        theme: Look.light.theme,
        navigatorObservers: [pages],
        builder: (context, child) => SwipeAsks(pages: pages, child: child!),
        home: Frame(
          place: place,
          last: last,
          lock: lock,
          profiles: three,
          screen: (spot, _) => TabBody(spot.said, children: const []),
        ),
      ),
    );
    await openLab(tester);
    OpenPages.holdsUnsaved(tester.element(find.textContaining('Of 3')), 'it', true);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(5, 300), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect([find.textContaining('Of 3').evaluate().length, place.spot], [1, RecordsPage.labs]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets("the last one isn't there any more: the first", (tester) async {
    await show(tester);
    last.choose(99);
    await tester.pumpAndSettle();
    expect(find.text("Ada's today"), findsOneWidget);
  });

  for (final spot in everySpot) {
    everyoneCanUse(
      'three profiles, the long name, ${spot.said}',
      last: "$long's ${nameOf(spot)}",
      cut: long,
      show: (tester) async {
        await show(tester);
        last.choose(8);
        await goTo(tester, spot);
      },
    );
  }
  everyoneCanUse(
    "a record's page, the long name",
    last: 'Of 8, $long',
    cut: long,
    show: (tester) async {
      await show(tester);
      await openLab(tester, three.last);
    },
  );
  group('with the real letters', () {
    setUpAll(realLetters);
    for (final wide in [320.0, 360.0, 412.0]) {
      for (final text in [1.0, 2.0, 3.0]) {
        for (final spot in <Spot>[...FrameTab.values, ...RecordsPage.values]) {
          testWidgets('the bar covers nothing of ${spot.said}, $wide wide, text at ${text * 100}%', (tester) async {
            smallPhone(tester, text: text);
            tester.view.physicalSize = Size(wide, 640);
            tester.view.padding = const FakeViewPadding(top: 24, bottom: 34);
            await show(
              tester,
              body: (spot, _) => TabBody(
                spot.said,
                children: [
                  for (var i = 0; i < 30; i++) Text('Line $i'),
                  FilledButton(onPressed: () {}, child: const Text('The last')),
                ],
              ),
            );
            await goTo(tester, spot);
            await tester.drag(find.byType(TabBody), const Offset(0, -9000));
            await tester.pumpAndSettle();
            final bar = tester.getRect(plus), button = tester.getRect(find.byType(FilledButton));
            expect(button.bottom, lessThan(bar.top));
            expect(tester.getRect(find.byType(TabBody)).bottom, lessThanOrEqualTo(bar.top));
            expect(find.text('The last').hitTestable(), findsOneWidget);
            for (final said in ['Today', 'Records']) {
              final its = tester.getRect(foot(said));
              expect([its.height, its.left, its.right], [lessThan(40), greaterThan(16), lessThan(wide - 16)]);
            }
            expect(bar.bottom, lessThanOrEqualTo(640 - 34));
            expect([torn(tester), tester.takeException()], [isEmpty, null]);
          });
        }
      }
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
