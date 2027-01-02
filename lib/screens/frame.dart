import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart' show HorizontalDragGestureRecognizer;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../icon.dart';
import '../last_profile.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../meds.dart' show Med;
import '../motion.dart';
import '../opening.dart' show Profile;
import '../person_colours.dart';
import '../records.dart' show Kind;
import 'greeting.dart';
import 'over.dart';
import 'page.dart';
import 'person_sheet.dart';
import 'question.dart';
import 'record_notes.dart';
import 'timeline/timeline_screen.dart' show SearchButton;

/// What can stand in the frame, one at a time.
sealed class Spot {
  String get said;
}

/// The two places at the foot.
enum FrameTab implements Spot {
  today('Today'),
  records('Records');

  const FrameTab(this.said);
  @override
  final String said;
}

/// What's opened from Records, with a way back there.
enum RecordsPage implements Spot {
  labs('Labs'),
  meds('Medicines'),
  timeline('Timeline'),
  documents('Papers'),
  alsoSaved('Allergies and conditions');

  const RecordsPage(this.said);
  @override
  final String said;
}

/// What's behind a person's initial and is the app's own, or needs what's around the frame. It has no bar at the foot.
enum MorePage implements Spot {
  backups('Backups', Lucide.archive),
  lock('Lock', Lucide.lock),
  added('What you added', Lucide.fileUp),
  about('About Sanguity', Lucide.info);

  const MorePage(this.said, this.icon);
  @override
  final String said;
  final Lucide icon;
}

/// What each lies over: a page over Records, and Records over Today.
final _order = <Spot>[...FrameTab.values, ...RecordsPage.values, ...MorePage.values];

/// The way to what takes something out of the records again.
const toAddedSaid = 'tap the initial at the top, then What you added';

/// The pages behind a person's initial that are that person's, over the frame.
enum PersonPage { changes, export, profile }

/// What two of those are called.
abstract final class MoreRow {
  static const changes = 'Changes you made', export = 'Export';
}

/// The moment a tapped reminder was of; not [isExact], when it was tapped, as the phone didn't say.
typedef Reminded = ({DateTime at, bool isExact});

/// Where in the frame a person is. Kept outside it, as the way to a backup takes the frame's place and then gives it back.
class Place extends ChangeNotifier {
  FrameTab _tab = FrameTab.today;
  RecordsPage? _page;
  MorePage? _settings;

  bool _searches = false;
  RecordsPage? _searchedFrom;

  FrameTab get tab => _tab;

  /// The one that's open in Records, whichever tab shows. null is Records itself.
  RecordsPage? get page => _page;

  /// The one of the app's own that's open over both tabs, if any.
  MorePage? get settings => _settings;

  /// What shows.
  Spot get spot =>
      _settings ??
      switch (_tab) {
        FrameTab.today => FrameTab.today,
        FrameTab.records => _page ?? FrameTab.records,
      };

  /// Whether the Timeline is searched. What for is only in its field.
  bool get searches => _searches;

  /// The name at the top of what shows.
  String get heading => spot == RecordsPage.timeline && _searches ? searchSaid : spot.said;
  static const searchSaid = 'Search';

  /// Whether Back leaves the app.
  bool get isFirst => spot == FrameTab.today;

  /// How far each part was scrolled.
  PageStorageBucket get scrolled => _scrolled;
  PageStorageBucket _scrolled = PageStorageBucket();

  /// As at an opening: for other records than before.
  void startAfresh() {
    _tab = FrameTab.today;
    _page = null;
    _settings = null;
    _med = null;
    _dose = null;
    forAnother();
  }

  /// Another person's records come into the same place: nothing of how the one before left it is there for them, nor for
  /// that one later.
  void forAnother() {
    _endSearch();
    _list = null;
    _toAllergies = false;
    _toDoses = false;
    _scrolled = PageStorageBucket();
    notifyListeners();
  }

  /// A tap on a tab. On that of Records while a page of it shows: back to Records itself.
  void show(FrameTab tab) {
    if (tab == _tab && _settings == null && tab == FrameTab.records) {
      _page = null;
      _searches = false;
    }
    _settings = null;
    _tab = tab;
    notifyListeners();
  }

  /// In Records; null: Records itself.
  void open(RecordsPage? page) {
    _searches = false;
    _settings = null;
    _tab = FrameTab.records;
    _page = page;
    notifyListeners();
  }

  void openSettings(MorePage page) {
    _settings = page;
    notifyListeners();
  }

  /// The kind the Timeline is to show once it's there, or with null all of them.
  ({Kind? kind})? _list;

  /// The Timeline, of one [kind] or of all.
  void openTimeline({Kind? kind}) {
    _list = (kind: kind);
    open(RecordsPage.timeline);
  }

  /// That kind: told once.
  ({Kind? kind})? takeList() {
    final list = _list;
    _list = null;
    return list;
  }

  bool _toAllergies = false;

  /// The page with the allergies, and those in sight.
  void openAllergies() {
    _toAllergies = true;
    open(RecordsPage.alsoSaved);
  }

  /// Whether they're to be brought into sight: told once.
  bool takeAllergies() {
    final it = _toAllergies;
    _toAllergies = false;
    return it;
  }

  bool _toDoses = false;

  /// Medications, with today's doses open and in sight.
  void openDoses() {
    _toDoses = true;
    open(RecordsPage.meds);
  }

  /// Whether they're to be: told once.
  bool takeDoses() {
    final it = _toDoses;
    _toDoses = false;
    return it;
  }

  /// A medication whose page Medications opens once it shows, whose it is, and what's said of it there.
  (int, ({Med med, String said}))? _med;

  void openMed(Profile profile, Med med, {required String said}) {
    _med = (profile.person, (med: med, said: said));
    open(RecordsPage.meds);
  }

  /// That medication, if it's this person's: told once.
  ({Med med, String said})? takeMed(Profile profile) {
    final med = _med;
    _med = null;
    return med?.$1 == profile.person ? med!.$2 : null;
  }

  /// The dose a reminder was of, for Medications to bring into sight once it shows, and whose it is.
  (int, Reminded)? _dose;

  void showDose(Profile profile, Reminded dose) {
    _dose = (profile.person, dose);
    open(RecordsPage.meds);
  }

  /// That one, if it's this person's: told once.
  Reminded? takeDose(Profile profile) {
    final dose = _dose;
    _dose = null;
    return dose?.$1 == profile.person ? dose!.$2 : null;
  }

  /// The Timeline with its field. It goes back to where it was opened from.
  void search() {
    if (!_searches) _searchedFrom = _tab == FrameTab.records ? _page : null;
    open(RecordsPage.timeline);
    _searches = true;
    notifyListeners();
  }

  void endSearch() {
    if (!_searches) return;
    _endSearch();
    notifyListeners();
  }

  void _endSearch() {
    if (_searches) _page = _searchedFrom;
    _searches = false;
  }

  /// From one of the app's own pages to where it was opened, from the search to where that was, from a page of Records to
  /// Records, from Records to Today.
  void back() {
    if (_settings != null) {
      _settings = null;
    } else if (_tab == FrameTab.records && _searches) {
      _endSearch();
    } else if (_tab == FrameTab.records && _page != null) {
      _page = null;
    } else {
      _tab = FrameTab.today;
    }
    notifyListeners();
  }
}

/// What's around every screen with records: whose they are at the top, the two places and "+" at the foot.
class Frame extends StatelessWidget {
  const Frame({
    super.key,
    required this.place,
    required this.last,
    required this.lock,
    required this.profiles,
    this.add,
    this.addPerson,
    this.openTheirs,
    this.openHospitals,
    this.instead,
    this.around,
    this.now = DateTime.now,
    required this.screen,
  });
  final Place place;
  final LastProfile last;
  final Lock lock;

  /// At least one.
  final List<Profile> profiles;

  /// What "+" does. null: nothing just now.
  final VoidCallback? add;

  /// The way to another person, at the end of the list of them. null: there's none, and no button for it.
  final VoidCallback? addPerson;

  /// Opens one of the pages that are this person's. null: there's none, and no button for them.
  final void Function(PersonPage page, Profile profile)? openTheirs;

  /// To this person's hospitals. null: this build can't connect to any, or these are the made-up records.
  final void Function(Profile profile)? openHospitals;

  /// What all that adds somebody or saves the records leads to, where they're the made-up ones. null: they aren't.
  final VoidCallback? instead;

  /// What's around all of a person's parts, and goes with them.
  final Widget Function(Profile profile, Widget parts)? around;

  /// The phone's clock.
  final DateTime Function() now;

  /// One part, for the profile that shows.
  final Widget Function(Spot spot, Profile profile) screen;

  /// Whose records show.
  static Profile whose(List<Profile> profiles, LastProfile last) =>
      profiles.firstWhere((profile) => profile.id == last.id, orElse: () => profiles.first);

  Widget _around(Profile profile, Widget parts) => around?.call(profile, parts) ?? parts;

  Future<void> _openPerson(BuildContext context) async {
    final shown = whose(profiles, last);
    final what = await openSheet<Object>(
      context,
      settings: OpenPages.everyone,
      until: lock,
      ground: Look.of(context).page,
      builder: (_) => PersonSheet(
        profiles,
        shown,
        lock: lock,
        adds: addPerson != null,
        hasTheirs: openTheirs != null,
        hospitals: openHospitals == null ? null : () => openHospitals!(shown),
      ),
    );
    switch (what) {
      case PersonSheet.another || MorePage.backups || PersonPage.export when instead != null:
        instead!();
      case final int id:
        if (id != shown.id) place.forAnother();
        last.choose(id);
      case PersonSheet.another:
        addPerson?.call();
      case final MorePage page:
        place.openSettings(page);
      case final PersonPage page:
        openTheirs?.call(page, shown);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([place, last]),
    builder: (context, _) {
      final shown = whose(profiles, last), spot = place.spot;
      return PopScope(
        canPop: place.isFirst,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) place.back();
        },
        child: Scaffold(
          body: EdgeSwipe(
            isOn: () => place.spot is! FrameTab, // these pages are no routes
            swiped: place.back,
            child: SafeArea(
              bottom: spot is MorePage, // else the bar at the foot sees to it
              child: Column(
                children: [
                  if (spot is MorePage)
                    BackBar(place.back, profile: spot == MorePage.added ? shown : null) // whose they are
                  else
                    _Top(
                      spot: spot,
                      shown: shown,
                      isOneOfSeveral: profiles.length > 1,
                      place: place,
                      now: now,
                      openPerson: () => unawaited(_openPerson(context)),
                    ),
                  Expanded(
                    child: PageStorage(
                      bucket: place.scrolled,
                      // The key is the person's, for what's kept of a part as for how far it was scrolled: whatever one
                      // person's parts hold, or still wait for, is gone once another's show
                      child: KeyedSubtree(
                        key: PageStorageKey(shown.person),
                        child: _around(shown, _Spots(spot: spot, screen: (spot) => screen(spot, shown))),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: spot is MorePage ? null : FootBar(place, add),
        ),
      );
    },
  );
}

/// One part at a time. Each is made when it first shows, and then stays as it was left; but the app's own pages go once
/// they're closed. A page slides over what it was opened from, and the two tabs fade.
class _Spots extends StatefulWidget {
  const _Spots({required this.spot, required this.screen});
  final Spot spot;
  final Widget Function(Spot spot) screen;

  @override
  State<_Spots> createState() => _SpotsState();
}

class _SpotsState extends State<_Spots> with SingleTickerProviderStateMixin {
  final _made = <Spot>{};
  late final _moves = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _from != null) setState(() => _from = null);
    });
  Spot? _from; // still on its way out

  @override
  void didUpdateWidget(_Spots old) {
    super.didUpdateWidget(old);
    if (widget.spot == old.spot) return;
    final time = Motion.of(context, _slides(old.spot, widget.spot) ? Motion.page : Motion.quick);
    _from = time == Duration.zero ? null : old.spot;
    _moves.duration = time;
    time == Duration.zero ? _moves.value = 1 : _moves.forward(from: 0);
  }

  @override
  void dispose() {
    _moves.dispose();
    super.dispose();
  }

  static bool _slides(Spot one, Spot other) => (one is FrameTab) != (other is FrameTab);

  /// Where a part is on its way, and how much of it is seen.
  (Animation<Offset>, Animation<double>) _way(Spot spot) {
    const still = AlwaysStoppedAnimation(Offset.zero), whole = kAlwaysCompleteAnimation;
    final from = _from, comes = spot != from;
    if (from == null || comes && spot != widget.spot) return (still, whole);
    final isOver = _order.indexOf(spot) > _order.indexOf(comes ? from : widget.spot);
    final along = _moves.drive(CurveTween(curve: Motion.curve));
    if (_slides(from, widget.spot)) {
      final away = isOver ? const Offset(1, 0) : const Offset(-.22, 0);
      return (along.drive(Tween(begin: comes ? away : Offset.zero, end: comes ? Offset.zero : away)), whole);
    }
    return (still, isOver ? along.drive(Tween(begin: comes ? 0 : 1, end: comes ? 1 : 0)) : whole);
  }

  /// In the same place of the tree whatever moves, so that it stays as it was left.
  Widget _part(Spot spot, Color page) {
    final isHere = spot == widget.spot;
    final (at, seen) = _way(spot);
    return Offstage(
      key: ValueKey(spot),
      offstage: !isHere && spot != _from,
      child: TickerMode(
        enabled: isHere,
        // What isn't there any more isn't read out, tapped or typed in, also while it still goes
        child: ExcludeFocus(
          excluding: !isHere,
          child: IgnorePointer(
            ignoring: !isHere,
            child: ExcludeSemantics(
              excluding: !isHere,
              child: SlideTransition(
                position: at,
                textDirection: Directionality.of(context),
                child: FadeTransition(
                  opacity: seen,
                  child: ColoredBox(color: page, child: widget.screen(spot)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = Look.of(context).page;
    _made
      ..removeWhere((spot) => spot is MorePage && spot != _from)
      ..add(widget.spot);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final spot in _order)
            if (_made.contains(spot)) _part(spot, page),
        ],
      ),
    );
  }
}

/// A name in a bar at the top, on one line.
class _Whose extends StatelessWidget {
  const _Whose(this.profile);
  final Profile profile;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Avatar(profile),
        Flexible(
          child: Text(
            profile.name,
            maxLines: 1, // the sheet behind the initial has all of it
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ],
    ),
  );
}

/// The bar of a page with a way back.
class BackBar extends StatelessWidget {
  const BackBar(this.back, {super.key, this.profile, this.button});
  final VoidCallback back;

  /// Whose page it is, where the tabs don't show it.
  final Profile? profile;

  /// At the bar's end.
  final Widget? button;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(4, 4, Look.edge, 4),
    child: Row(
      children: [
        BackArrow(back),
        if (profile case final profile?) Expanded(child: _Whose(profile)),
        ?button,
      ],
    ),
  );
}

/// A page about one thing among a person's records, over the tabs: a lab, a medication, a record. It's a route of the
/// app's, so the lock covers it too, and [OpenPages] closes it once that person isn't there any more.
class RecordPage extends StatelessWidget {
  const RecordPage({
    super.key,
    required this.profile,
    required this.title,
    this.button,
    this.hasNotes = true,
    required this.child,
  });
  final Profile profile;

  /// What it's about.
  final String title;

  /// What can be done with it, at the end of the bar.
  final Widget? button;

  /// Whether what was put right in a record opened from here is said here: not on the page of one that's just hidden, as it
  /// closes.
  final bool hasNotes;

  /// All that's below the bar, and scrolls by itself.
  final Widget child;

  /// [body] is all that's below the [title]. Ends once the page is closed.
  static Future<void> open(
    BuildContext context, {
    required Profile profile,
    required String title,
    required Widget Function(Profile profile) body,
  }) => push(
    context,
    profile: profile,
    page: (profile) => RecordPage(
      profile: profile,
      title: title,
      child: PageBody(children: [Heading(title), body(profile)]),
    ),
  );

  /// For a page that makes its own [RecordPage], as its title or its button change.
  static Future<void> push(
    BuildContext context, {
    required Profile profile,
    required Widget Function(Profile profile) page,
    RecordsHere? around,
  }) {
    // A route isn't below the page it's opened from, so what that page has around it is handed on
    final here = around ?? RecordsScope.maybeOf(context);
    return Navigator.of(context)
        .push(_RecordRoute(profile, here == null ? page : (profile) => RecordsScope(here, child: page(profile))));
  }

  @override
  Widget build(BuildContext context) => Named(
    title,
    child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            BackBar(() => Navigator.maybePop(context), profile: profile, button: button),
            Expanded(
              child: RecordNotes(isPlace: hasNotes, child: child),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RecordRoute extends PageRoute<void> with MaterialRouteTransitionMixin<void> {
  _RecordRoute(this.profile, this.page);
  Profile profile;
  final Widget Function(Profile profile) page;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Motion.of(navigator!.context, super.transitionDuration);
  @override
  Duration get reverseTransitionDuration => Motion.of(navigator!.context, super.reverseTransitionDuration);

  @override
  Widget buildContent(BuildContext context) => page(profile);

  void renamed(Profile now) {
    if (now.name == profile.name) return;
    profile = now;
    changedExternalState(); // drawn again
  }
}

/// What's open over the tabs: pages, lists, questions.
class OpenPages extends NavigatorObserver {
  final _open = <Route<dynamic>>[]; // the lowest first
  final _unsaved = <Route<dynamic>, _Unsaved>{};

  /// For a form in any route over the tabs, with a [context] in it: whether [field] has something that isn't saved. Each
  /// field has its own name here, and says no once it's saved or taken away. While one says yes, Back, an iPhone's swipe
  /// and a tap beside a dialog ask before the route closes; and if the app has to close it, it says that something is lost.
  ///
  /// Navigator.pop doesn't ask. It's for a form that has saved; a button that only leaves takes Navigator.maybePop.
  ///
  /// [asks] is for what isn't written, in other words than a form's: whether to leave. [mayBeSaved]: whether nobody knows if
  /// it was saved after all, and then nothing says that it isn't: each field has its own.
  static void holdsUnsaved(
    BuildContext context,
    Object field,
    bool it, {
    Future<bool> Function()? asks,
    bool Function()? mayBeSaved,
  }) {
    final route = ModalRoute.of(context);
    final pages = Navigator.maybeOf(context)?.widget.observers.whereType<OpenPages>().firstOrNull;
    if (route == null || pages == null || !pages._open.contains(route)) {
      assert(route != null && !route.isActive, 'This is on no route over the tabs'); // (one that's closing is fine)
      return;
    }
    assert(
      route is! ModalBottomSheetRoute || !route.enableDrag && route.showDragHandle != true,
      "A drag closes this sheet without asking: with a field it needs enableDrag: false, and no handle",
    );
    pages._unsaved.putIfAbsent(route, () => _Unsaved(() => pages._ask(route), route))
      ..asks = asks
      ..holds(field, it, mayBeSaved);
    pages._tellTyped();
  }

  /// What's on top; null: the tabs.
  ValueListenable<Route<dynamic>?> get top => _top;
  final _top = ValueNotifier<Route<dynamic>?>(null);

  /// Whether something typed anywhere over the tabs isn't saved.
  ValueListenable<bool> get typed => _typed;
  final _typed = ValueNotifier(false);
  void _tellTyped() => _typed.value = _unsaved.values.any((it) => it.any);

  /// Whether some of that can be in the records, though nothing said so.
  bool get mayBeSaved => _unsaved.values.any(_mayBe);
  static bool _mayBe(_Unsaved? it) => it?._fields.values.any((mayBe) => mayBe?.call() ?? false) ?? false;

  /// Of a dialog that says something a person has to read, whatever it came over.
  static const told = RouteSettings(name: 'told');

  /// Whose page it is that [context] is on; null: no person's, or the tabs.
  static Profile? whose(BuildContext context) => switch (ModalRoute.of(context)) {
    final _RecordRoute route => route.profile,
    _ => null,
  };

  /// Of a sheet with all the profiles, which isn't right any more once they're others.
  static const everyone = RouteSettings(name: 'profiles');

  /// Closes [route], with what's over it but for what's [told] there.
  static void close(NavigatorState navigator, Route<dynamic> route) {
    final open = navigator.widget.observers.whereType<OpenPages>().firstOrNull?._open ?? const [];
    final over = open.sublist(open.indexOf(route) + 1);
    if (over.any((it) => it.settings == told)) {
      [route, ...over.where((it) => it.settings != told)].reversed.forEach(navigator.removeRoute);
    } else {
      navigator
        ..popUntil((it) => it == route)
        ..pop();
    }
  }

  Future<void> _ask(Route<dynamic> route) async {
    final leaves = await (_unsaved[route]?.asks ?? () => _asksToLeave(mayBe: _mayBe(_unsaved[route])))();
    if (leaves && route.isCurrent) navigator!.pop();
  }

  Future<bool> _asksToLeave({required bool mayBe}) => Question.ask(
    navigator!.context,
    title: mayBe ? 'Leave this page?' : 'Leave without saving?',
    about: [
      mayBe
          ? "What you typed here may be saved. Look whether it's there before you type it again."
          : "What you typed here isn't saved.",
    ],
    does: 'Leave',
    loses: true,
  );

  /// Whether leaving what's on top has to be asked first, where an iPhone's swipe would leave it.
  bool get _swipeAsks => _open.lastOrNull is PageRoute && (_unsaved[_open.last]?.any ?? false);

  /// So that the tabs show. What has something unsaved asks first. Returns whether all of it went.
  Future<bool> closeAll() async {
    while (_open.isNotEmpty) {
      final top = _open.last;
      if (_unsaved[top]?.any ?? false) {
        await _ask(top);
        if (_open.contains(top)) return false;
      } else {
        navigator!.removeRoute(top);
      }
    }
    return true;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _open.add(route);
    _closeKeyboard();
    _top.value = _open.lastOrNull;
  }

  /// A field under a page or a question gives up the keys: with them it would have the keyboard back as that goes, also one
  /// that the person had closed.
  static void _closeKeyboard() {
    final field = FocusManager.instance.primaryFocus;
    if (field?.context?.findAncestorStateOfType<EditableTextState>() != null) field!.unfocus();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _gone(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _open.indexOf(oldRoute);
    if (at < 0) return; // the tabs' own
    _unsaved.remove(oldRoute);
    newRoute == null ? _open.removeAt(at) : _open[at] = newRoute;
    _top.value = _open.lastOrNull;
  }

  void _gone(Route<dynamic> route) {
    _open.remove(route);
    _unsaved.remove(route);
    _top.value = _open.lastOrNull;
    _tellTyped();
  }

  /// Now that [people] are there instead of [before], none once the records have closed: takes away whatever is about
  /// someone else, with all that's over it, and the list of profiles if it isn't right any more. What's no person's page
  /// is about [whose] tabs it's over. Returns whether something typed is lost.
  bool keepOnly(List<Profile> people, {required List<Profile> before, required Profile whose}) {
    Profile? now(Profile then) => people.where((profile) => profile.person == then.person).firstOrNull;
    Iterable<(int, String)> said(List<Profile> all) => all.map((profile) => (profile.person, profile.name));
    final sameList = listEquals([...said(before)], [...said(people)]);
    var about = whose, goes = false;
    final going = <Route<dynamic>>[];
    for (final route in _open) {
      if (route is _RecordRoute) about = route.profile;
      final still = now(about);
      goes |= still == null;
      if (goes || !sameList && route.settings == everyone) {
        going.add(route);
      } else if (route is _RecordRoute) {
        route.renamed(still!);
      }
    }
    final lost = going.any((route) => _unsaved[route]?.any ?? false);
    // Not popped: that shows it going, which can wait until the app is unlocked
    going.reversed.forEach(navigator!.removeRoute);
    return lost;
  }
}

/// Which fields of a route have something unsaved. The route asks this before it's left.
class _Unsaved implements PopEntry<Object?> {
  _Unsaved(this._ask, ModalRoute<dynamic> route) {
    route.registerPopEntry(this);
  }
  final VoidCallback _ask;
  Future<bool> Function()? asks;
  final _fields = <Object, bool Function()?>{}; // each with whether it may be saved

  bool get any => _fields.isNotEmpty;

  void holds(Object field, bool it, bool Function()? mayBeSaved) {
    it ? _fields[field] = mayBeSaved : _fields.remove(field);
    canPopNotifier.value = !any;
  }

  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier(true);

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop && any) _ask();
  }

  @override
  void onPopInvoked(bool didPop) {}
}

/// Asks where an iPhone's swipe from the edge would leave a page with something unsaved: Flutter lets such a page be
/// swiped away without a question, or not at all. Around the app's Navigator.
class SwipeAsks extends StatelessWidget {
  const SwipeAsks({super.key, required this.pages, required this.child});
  final OpenPages pages;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      EdgeSwipe(isOn: () => pages._swipeAsks, swiped: () => pages.navigator!.maybePop(), child: child);
}

/// An iPhone's swipe from the edge, for what isn't a route that Flutter would let it leave.
class EdgeSwipe extends StatefulWidget {
  const EdgeSwipe({super.key, required this.isOn, required this.swiped, required this.child});

  /// Whether there's something to leave now.
  final bool Function() isOn;
  final VoidCallback swiped;
  final Widget child;

  @override
  State<EdgeSwipe> createState() => _EdgeSwipeState();
}

class _EdgeSwipeState extends State<EdgeSwipe> {
  static const _edge = 20.0, _far = 40.0; // the edge is as wide as Flutter's own
  double _moved = 0;
  late final _drag = HorizontalDragGestureRecognizer(debugOwner: this)
    ..onStart = ((_) => _moved = 0)
    ..onUpdate = ((drag) => _moved += drag.primaryDelta ?? 0)
    ..onEnd = (_) {
      if (_moved > _far && widget.isOn()) widget.swiped();
    };

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (finger) {
      if (Theme.of(context).platform != TargetPlatform.iOS || !widget.isOn()) return;
      final edge = math.max(_edge, MediaQuery.paddingOf(context).left);
      if (finger.localPosition.dx < edge) _drag.addPointer(finger);
    },
    child: widget.child,
  );
}

/// The bar of a tab or of a page of Records: what it is, or on Today a greeting, and whose records these are.
class _Top extends StatelessWidget {
  const _Top({
    required this.spot,
    required this.shown,
    required this.isOneOfSeveral,
    required this.place,
    required this.now,
    required this.openPerson,
  });
  final Spot spot;
  final Profile shown;

  /// Whether there are others on the phone: two can have the same initial, so the name stands there too.
  final bool isOneOfSeveral;
  final Place place;
  final DateTime Function() now;
  final VoidCallback openPerson;

  /// Between a greeting and the initial: a long name would else touch it.
  static const _apart = Look.gap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(spot is FrameTab ? Look.edge : 4, 4, Look.edge - 4, 4),
      child: Row(
        children: [
          if (spot is! FrameTab) BackArrow(place.back),
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: Look.largest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (spot == FrameTab.today)
                    Greeting(shown.name, now: now, beside: PersonButton.wide - 4 + _apart)
                  else ...[
                    Heading(place.heading, small: spot is! FrameTab),
                    if (isOneOfSeveral)
                      // (for the eye only: the initial says it)
                      ExcludeSemantics(
                        child: Text(
                          shown.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (spot == RecordsPage.timeline && !place.searches) SearchButton(place),
          if (spot == FrameTab.today) const SizedBox(width: _apart),
          PersonButton(shown, open: openPerson),
        ],
      ),
    );
  }
}

/// A person's initial: whose records these are, and the way to the other people and to what's the app's own.
class PersonButton extends StatelessWidget {
  const PersonButton(this.profile, {super.key, required this.open});
  final Profile profile;
  final VoidCallback open;
  static const wide = 48.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${profile.name}, whose records these are. Opens people and settings.',
    onTap: open,
    excludeSemantics: true,
    child: InkResponse(
      onTap: open,
      radius: 28,
      child: SizedBox.square(
        dimension: wide,
        child: Center(child: Avatar(profile, wide: 40)),
      ),
    ),
  );
}

/// The two places, and "+" between them. It floats at the foot, and what's in the frame ends above it. It's gone while
/// there's a keyboard.
class FootBar extends StatelessWidget {
  const FootBar(this.place, this.add, {super.key});
  final Place place;

  /// null: not just now.
  final VoidCallback? add;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    final look = Look.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Center(
          heightFactor: 1,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: look.surface,
              shadows: look.shadow,
              shape: StadiumBorder(side: BorderSide(color: look.ring)),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Flexible(child: _Side(place, FrameTab.today)),
                    IconButton.filled(
                      onPressed: add,
                      tooltip: 'Add something',
                      icon: LucideIcon(Lucide.plus, color: look.onFill),
                      style: IconButton.styleFrom(minimumSize: const Size.square(56), shape: const CircleBorder()),
                    ),
                    Flexible(child: _Side(place, FrameTab.records)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the two.
class _Side extends StatelessWidget {
  const _Side(this.place, this.tab);
  final Place place;
  final FrameTab tab;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isOn = place.tab == tab;
    return Semantics(
      button: true,
      selected: isOn,
      child: Material(
        color: isOn ? look.selected : look.surface,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => place.show(tab),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 112, minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                // As large as there's room for beside the other two
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: Look.largest,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tab.said,
                      style: Theme.of(context).textTheme.labelLarge!.copyWith(color: isOn ? look.ink : look.muted),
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
}

const addPersonSaid = 'Add another person';

/// The first letter of a name in the person's colour, for the eye only.
class Avatar extends StatelessWidget {
  const Avatar(this.profile, {super.key, this.wide = Look.avatar});
  final Profile profile;
  final double wide;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: wide,
      height: wide,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Look.of(context).people[PersonColoursScope.of(context, profile.id)],
      ),
      child: Text(
        profile.name.characters.take(1).toUpperCase().string,
        textScaler: TextScaler.noScaling, // it's a picture
        style: Theme.of(context).textTheme.labelLarge!.copyWith(color: Look.onBrand),
      ),
    ),
  );
}
