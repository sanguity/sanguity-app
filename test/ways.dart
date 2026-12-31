import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, Text;
import 'package:sanguity_app/doses.dart' show justNow;
import 'package:sanguity_app/screens/adding/add_sheet.dart' show AddSheet;
import 'package:sanguity_app/screens/fold.dart' show Fold;
import 'package:sanguity_app/screens/frame.dart';

/// The ways through the app, for the tests of what's at their end.

/// One of the two places at the foot.
Finder foot(String said) => find.descendant(of: find.byType(FootBar), matching: find.text(said));

/// Words that aren't the name of a place at the foot.
Finder above(String said) => find.byElementPredicate(
  (it) => switch (it.widget) {
    final Text text => text.data == said && it.findAncestorWidgetOfExactType<FootBar>() == null,
    _ => false,
  },
  description: '"$said" above the foot',
);

/// The greeting on Today, with somebody's name.
Finder greets(String name) => find.byElementPredicate(
  (it) => switch (it.widget) {
    final Text text => RegExp('^Good (morning|afternoon|evening), ${RegExp.escape(name)}\$').hasMatch(text.data ?? ''),
    _ => false,
  },
  description: 'the greeting of $name',
);

/// One of the ways in the sheet of "+": Today has the same ones where there are no records.
Finder way(String said) => find.descendant(of: find.byType(AddSheet), matching: find.text(said));

Finder get plus => find.byTooltip('Add something');

/// A page of Records by what a person calls it.
const _pages = {
  'Labs': RecordsPage.labs,
  'Medicines': RecordsPage.meds,
  'Timeline': RecordsPage.timeline,
  'Papers': RecordsPage.documents,
};

extension Ways on WidgetTester {
  Place get place => widget<Frame>(find.byType(Frame, skipOffstage: false)).place;

  /// Taps the way to "Today", "Records", a page of Records, or behind the initial ("Ways"). The last tap isn't waited for.
  Future<void> go(String where) async {
    if (where == 'Ways') return tap(find.byType(PersonButton));
    if (where == 'Today') return tap(foot(where));
    if (where == 'Records') {
      final wasPage = place.tab == FrameTab.records && place.page != null;
      if (place.tab != FrameTab.records) await tap(foot(where));
      if (wasPage || place.page != null) await tap(foot(where)); // to Records itself
      return;
    }
    final page = _pages[where]!;
    if (place.spot == page) return;
    if (place.spot != FrameTab.records) {
      await go('Records');
      await pump();
      await pump(const Duration(milliseconds: 500)); // it has slid in by then
    }
    // (with no record there's no "See all")
    if (page == RecordsPage.timeline && find.text('See all').evaluate().isEmpty) return place.openTimeline();
    final it = find.text(page == RecordsPage.timeline ? 'See all' : where);
    await ensureVisible(it.first);
    await pump();
    await tap(it.first);
  }

  /// Another person, whatever still loads.
  Future<void> choose(String to) async {
    await tap(find.byType(PersonButton));
    await pump();
    await pump(const Duration(seconds: 1));
    final it = find.widgetWithText(ListTile, to);
    await ensureVisible(it);
    await pump();
    await tap(it);
    await pump();
    await pump(const Duration(seconds: 1));
  }

  /// The same, until all is still.
  Future<void> goes(String where) async {
    await go(where);
    await pumpAndSettle();
  }

  /// Taps the line of this fold, and waits as long as what's new there takes no tap.
  Future<void> unfold(String title) async {
    final line = find.descendant(of: find.widgetWithText(Fold, title), matching: find.text(title));
    await ensureVisible(line);
    await pumpAndSettle();
    await tap(line);
    await pumpAndSettle();
    await pump(justNow);
    await pumpAndSettle();
  }

  /// Every fold there is, one after the other.
  Future<void> unfoldAll() async {
    final titles = [for (final fold in widgetList<Fold>(find.byType(Fold))) fold.title];
    expect(titles, isNotEmpty);
    for (final title in titles) {
      await unfold(title);
    }
  }
}
