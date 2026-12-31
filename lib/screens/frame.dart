import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart' show HorizontalDragGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../last_profile.dart';
import '../look.dart';
import '../lucide.dart';
import '../meds.dart' show Med;
import '../motion.dart';
import '../opening.dart' show Profile;
import '../person_colours.dart';
import 'page.dart';
import 'question.dart';
import 'record_notes.dart';

enum FrameTab {
  overview('Overview', Lucide.layoutGrid),
  labs('Labs', Lucide.testTubeDiagonal),
  meds('Meds', Lucide.pill),
  timeline('Timeline', Lucide.chartGantt),
  more('More', Lucide.ellipsis);

  const FrameTab(this.said, this.icon);
  final String said;
  final Lucide icon;
}

enum MorePage {
  added('What you added', Lucide.fileUp),
  backups('Backups', Lucide.archive),
  lock('Lock', Lucide.lock),
  about('About Sanguity', Lucide.info);

  const MorePage(this.said, this.icon);
  final String said;
  final Lucide icon;
}

/// The way to what takes something out of the records again.
const inMoreSaid = 'More, then What you added';

/// The pages under More that are one person's, over the tabs, by what they're called.
abstract final class MoreRow {
  static const changes = 'Changes you made', export = 'Export';
}

/// The moment a tapped reminder was of; not [isExact], when it was tapped, as the phone didn't say.
typedef Reminded = ({DateTime at, bool isExact});

/// Where in the frame a person is. Kept outside it, as the way to a backup takes the frame's place and then gives it back.
class Place extends ChangeNotifier {
  FrameTab _tab = FrameTab.overview;
  MorePage? _page;

  bool _searches = false;

  FrameTab get tab => _tab;

  /// Whether the Timeline is searched. What for is only in its field.
  bool get searches => _searches;

  /// The one open under More, whichever tab shows. null is More's own list.
  MorePage? get page => _page;

  /// Whether Back leaves the app.
  bool get isFirst => _tab == FrameTab.overview;

  /// How far each tab was scrolled.
  PageStorageBucket get scrolled => _scrolled;
  PageStorageBucket _scrolled = PageStorageBucket();

  /// As at an opening: for other records than before.
  void startAfresh() {
    _tab = FrameTab.overview;
    _page = null;
    _med = null;
    _dose = null;
    _searches = false;
    _scrolled = PageStorageBucket();
    notifyListeners();
  }

  /// A tap on a tab. On More's while it shows: back to its list; on the Timeline's: its search ends.
  void show(FrameTab tab) {
    if (tab == _tab) {
      _page = null;
      _searches = false;
    }
    _tab = tab;
    notifyListeners();
  }

  /// A medication whose page Medications opens once it shows, whose it is, and what's said of it there.
  (int, ({Med med, String said}))? _med;

  void openMed(Profile profile, Med med, {required String said}) {
    _tab = FrameTab.meds;
    _med = (profile.person, (med: med, said: said));
    notifyListeners();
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
    _tab = FrameTab.meds;
    _dose = (profile.person, dose);
    notifyListeners();
  }

  /// That one, if it's this person's: told once.
  Reminded? takeDose(Profile profile) {
    final dose = _dose;
    _dose = null;
    return dose?.$1 == profile.person ? dose!.$2 : null;
  }

  /// Under More; null: its list.
  void open(MorePage? page) {
    _tab = FrameTab.more;
    _page = page;
    notifyListeners();
  }

  void search() {
    _tab = FrameTab.timeline;
    _searches = true;
    notifyListeners();
  }

  void endSearch() {
    if (!_searches) return;
    _searches = false;
    notifyListeners();
  }

  /// From a page of More to its list, from the search to the Timeline, from any other tab to the Overview.
  void back() {
    if (_tab == FrameTab.timeline && _searches) {
      _searches = false;
    } else if (_tab == FrameTab.more && _page != null) {
      _page = null;
    } else {
      _tab = FrameTab.overview;
    }
    notifyListeners();
  }
}

/// What's around every screen with records: whose they are at the top, the tabs at the foot.
class Frame extends StatelessWidget {
  const Frame({
    super.key,
    required this.place,
    required this.last,
    required this.profiles,
    this.actions = const [],
    this.addPerson,
    this.around,
    required this.screen,
  });
  final Place place;
  final LastProfile last;

  /// At least one.
  final List<Profile> profiles;

  /// At the end of the bar at the top: where the search and "+" go once they do something.
  final List<Widget> actions;

  /// The way to another person, at the end of the list of them. null: there's none, and no button for it.
  final VoidCallback? addPerson;

  /// What's around all of a person's tabs, and goes with them.
  final Widget Function(Profile profile, Widget tabs)? around;

  /// A tab's own part, for the profile that shows.
  final Widget Function(FrameTab tab, Profile profile) screen;

  /// Whose tabs show.
  static Profile whose(List<Profile> profiles, LastProfile last) =>
      profiles.firstWhere((profile) => profile.id == last.id, orElse: () => profiles.first);

  Widget _around(Profile profile, Widget tabs) => around?.call(profile, tabs) ?? tabs;

  void _choose(int id) {
    if (id != whose(profiles, last).id) place.endSearch(); // it's the one person's
    last.choose(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([place, last]),
    builder: (context, _) {
      final shown = whose(profiles, last);
      final look = Look.of(context), tab = place.tab;
      return PopScope(
        canPop: place.isFirst,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) place.back();
        },
        child: Scaffold(
          body: EdgeSwipe(
            isOn: () => place.tab == FrameTab.more && place.page != null, // More's own pages are no routes
            swiped: place.back,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (tab == FrameTab.more && place.page != null)
                    BackBar(place.back, profile: place.page == MorePage.added ? shown : null) // whose they are
                  else
                    _Top(profiles: profiles, shown: shown, choose: _choose, addPerson: addPerson, actions: actions),
                  Expanded(
                    child: PageStorage(
                      bucket: place.scrolled,
                      // The key is the person's, for what's kept of a tab as for how far it was scrolled: whatever one
                      // person's tabs hold, or still wait for, is gone once another's show
                      child: KeyedSubtree(
                        key: PageStorageKey(shown.person),
                        child: _around(shown, _Tabs(tab: tab, screen: (tab) => screen(tab, shown))),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: look.ring)),
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.1, // more, and "Overview" doesn't fit a small phone; each has its icon, and is read out
              child: NavigationBar(
                selectedIndex: tab.index,
                onDestinationSelected: (index) => place.show(FrameTab.values[index]),
                destinations: [
                  for (final tab in FrameTab.values) NavigationDestination(icon: LucideIcon(tab.icon), label: tab.said),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One tab's part at a time. Each is made when it first shows, and then stays as it was left.
class _Tabs extends StatefulWidget {
  const _Tabs({required this.tab, required this.screen});
  final FrameTab tab;
  final Widget Function(FrameTab tab) screen;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  final _made = <FrameTab>{};

  @override
  Widget build(BuildContext context) {
    _made.add(widget.tab);
    return IndexedStack(
      index: widget.tab.index,
      sizing: StackFit.expand,
      children: [for (final tab in FrameTab.values) _made.contains(tab) ? widget.screen(tab) : const SizedBox.shrink()],
    );
  }
}

/// A name in a bar at the top, on one line.
class _Whose extends StatelessWidget {
  const _Whose(this.profile, {this.chooses = false});
  final Profile profile;

  /// Whether a tap leads to the others.
  final bool chooses;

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
            maxLines: 1, // the list of profiles has all of it
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (chooses) const LucideIcon(Lucide.chevronDown),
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

class _Top extends StatelessWidget {
  const _Top({
    required this.profiles,
    required this.shown,
    required this.choose,
    required this.addPerson,
    required this.actions,
  });
  final List<Profile> profiles;
  final Profile shown;
  final void Function(int id) choose;
  final VoidCallback? addPerson;
  final List<Widget> actions;

  Future<void> _ask(BuildContext context) async {
    final what = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true, // as high as it needs with many profiles, or large text
      useSafeArea: true,
      showDragHandle: true,
      routeSettings: OpenPages.everyone,
      builder: (context) => _Profiles(profiles, shown, adds: addPerson != null),
    );
    if (what is int) choose(what);
    if (what == _Profiles.another) addPerson?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Also for one: the bar cuts a long name, and the list has all of it
    final who = _Whose(shown, chooses: true);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Look.edge - 4, 4, Look.edge, 4),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MergeSemantics(
                child: Semantics(
                  button: true,
                  hint: 'Choose whose records to see',
                  child: InkWell(onTap: () => _ask(context), borderRadius: Look.corner, child: who),
                ),
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

const addPersonSaid = 'Add another person';

/// The sheet with all of them. It ends with the number of the one that's tapped, or with [another].
class _Profiles extends StatelessWidget {
  const _Profiles(this.profiles, this.shown, {required this.adds});
  static const another = 'another';
  final List<Profile> profiles;
  final Profile shown;

  /// Whether another one can be added.
  final bool adds;

  @override
  Widget build(BuildContext context) => Named(
    'Whose records?',
    child: SingleChildScrollView(
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 8),
              child: Heading('Whose records?', small: true),
            ),
            for (final profile in profiles)
              ListTile(
                leading: Avatar(profile),
                title: Text(profile.name),
                selected: profile == shown,
                trailing: profile == shown ? const LucideIcon(Lucide.check) : null,
                onTap: () => Navigator.pop(context, profile.id),
              ),
            if (adds)
              ListTile(
                leading: const SizedBox(
                  width: Look.avatar,
                  child: Center(child: LucideIcon(Lucide.plus)),
                ),
                title: const Text(addPersonSaid),
                onTap: () => Navigator.pop(context, another),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The first letter of a name in the person's colour, for the eye only.
class Avatar extends StatelessWidget {
  const Avatar(this.profile, {super.key});
  final Profile profile;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: Look.avatar,
      height: Look.avatar,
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

/// In the place of a screen that isn't made yet.
class NothingYet extends StatelessWidget {
  const NothingYet(this.what, {super.key});
  final String what;

  @override
  Widget build(BuildContext context) => TabBody(
    what,
    children: [
      Heading(what),
      const Text(
        'Nothing here yet. This is an early version of Sanguity to try out, and this screen is still to come.',
      ),
    ],
  );
}
