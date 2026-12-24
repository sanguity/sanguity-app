import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../last_profile.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import 'page.dart';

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
  backups('Backups', Lucide.archive),
  lock('Lock', Lucide.lock),
  about('About Sanguity', Lucide.info);

  const MorePage(this.said, this.icon);
  final String said;
  final Lucide icon;
}

/// Where in the frame a person is. Kept outside it, as the way to a backup takes the frame's place and then gives it back.
class Place extends ChangeNotifier {
  FrameTab _tab = FrameTab.overview;
  MorePage? _page;

  FrameTab get tab => _tab;

  /// The one open under More, whichever tab shows. null is More's own list.
  MorePage? get page => _page;

  /// Whether Back leaves the app.
  bool get isFirst => _tab == FrameTab.overview;

  /// A tap on a tab. On More's while it shows: back to its list.
  void show(FrameTab tab) {
    if (tab == _tab) _page = null;
    _tab = tab;
    notifyListeners();
  }

  void open(MorePage page) {
    _tab = FrameTab.more;
    _page = page;
    notifyListeners();
  }

  /// From a page of More to its list, from any other tab to the Overview.
  void back() {
    if (_tab == FrameTab.more && _page != null) {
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
    required this.screen,
  });
  final Place place;
  final LastProfile last;

  /// At least one.
  final List<Profile> profiles;

  /// At the end of the bar at the top: where the search and "+" go once they do something.
  final List<Widget> actions;

  /// A tab's own part, for the profile that shows.
  final Widget Function(FrameTab tab, Profile profile) screen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([place, last]),
    builder: (context, _) {
      final shown = profiles.firstWhere((profile) => profile.id == last.id, orElse: () => profiles.first);
      final look = Look.of(context), tab = place.tab;
      return PopScope(
        canPop: place.isFirst,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) place.back();
        },
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (tab == FrameTab.more && place.page != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(padding: const EdgeInsets.all(4), child: BackArrow(place.back)),
                  )
                else
                  _Top(profiles: profiles, shown: shown, choose: last.choose, actions: actions),
                Expanded(
                  child: IndexedStack(
                    // All are there, so that each is as it was left
                    index: tab.index,
                    sizing: StackFit.expand,
                    children: [for (final tab in FrameTab.values) screen(tab, shown)],
                  ),
                ),
              ],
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

class _Top extends StatelessWidget {
  const _Top({required this.profiles, required this.shown, required this.choose, required this.actions});
  final List<Profile> profiles;
  final Profile shown;
  final void Function(int id) choose;
  final List<Widget> actions;

  Future<void> _ask(BuildContext context) async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true, // as high as it needs with many profiles, or large text
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _Profiles(profiles, shown),
    );
    if (id != null) choose(id);
  }

  @override
  Widget build(BuildContext context) {
    // With one there's nothing to choose, so it's no button
    final onTap = profiles.length > 1 ? () => _ask(context) : null;
    final who = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Avatar(shown.name),
          Flexible(
            child: Text(
              shown.name,
              maxLines: 1, // the Overview and the list of profiles have all of it
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (onTap != null) const LucideIcon(Lucide.chevronDown),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Look.edge - 4, 4, Look.edge, 4),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: onTap == null
                  ? who
                  : MergeSemantics(
                      child: Semantics(
                        button: true,
                        hint: 'Choose whose records to see',
                        child: InkWell(onTap: onTap, borderRadius: Look.corner, child: who),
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

/// The sheet with all of them. It ends with the number of the one that's tapped.
class _Profiles extends StatelessWidget {
  const _Profiles(this.profiles, this.shown);
  final List<Profile> profiles;
  final Profile shown;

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
                leading: Avatar(profile.name),
                title: Text(profile.name),
                selected: profile == shown,
                trailing: profile == shown ? const LucideIcon(Lucide.check) : null,
                onTap: () => Navigator.pop(context, profile.id),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The first letter of a name, for the eye only.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: Look.avatar,
      height: Look.avatar,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: Look.of(context).brand),
      child: Text(
        name.characters.take(1).toUpperCase().string,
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
