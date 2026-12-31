import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../changes.dart';
import '../corrections.dart';
import '../documents.dart';
import '../engine/engine.dart';
import '../intake.dart';
import '../labs.dart' show Labs;
import '../lock/lock.dart';
import '../meds.dart' show Meds;
import '../more.dart';
import '../opening.dart' show Profile;
import '../phone/phone.dart';
import '../records.dart';
import '../told.dart';
import 'documents/document_page.dart';
import 'frame.dart';
import 'labs/lab_page.dart';
import 'more/changes_page.dart';
import 'more/export_page.dart';
import 'more/profile_page.dart';
import 'record_notes.dart';
import 'timeline/added_page.dart';
import 'timeline/record_page.dart';

/// Around one person's tabs: any of them, and any page over them, opens a record or a document by [of], and what was put right in one is
/// said where it was opened from. With one [Corrections] for all of them, one thing at a time is put right, and sent once.
class RecordsAround extends StatefulWidget {
  const RecordsAround({
    super.key,
    required this.engine,
    required this.profile,
    required this.place,
    required this.lock,
    required this.changes,
    required this.intake,
    required this.phone,
    required this.folder,
    required this.told,
    this.ways,
    required this.child,
  });
  final Engine engine;
  final Profile profile;
  final Place place;
  final Lock lock;
  final Changes changes;

  /// It keeps what's to be said to this person until their tabs are there again.
  final Intake intake;
  final Phone phone;

  /// The app's own folder on the phone.
  final String folder;

  /// What Medications says of this person's.
  final ToldList told;

  /// What the profile's page can do; null: this has none.
  final ProfileWays? ways;

  /// The tabs.
  final Widget child;

  /// From a tab, or from a page that RecordPage.push or RecordPage.open put over one.
  static RecordsAroundState of(BuildContext context) => maybeOf(context)!;

  /// null: a page by itself, as in a test.
  static RecordsAroundState? maybeOf(BuildContext context) => RecordsScope.maybeOf(context) as RecordsAroundState?;

  @override
  State<RecordsAround> createState() => RecordsAroundState();
}

class RecordsAroundState extends State<RecordsAround> implements RecordsHere {
  late final Records records;
  late final Documents documents;
  late final More more;
  @override
  late final Corrections corrections;
  @override
  final places = NotePlaces();
  late Spot _spot = widget.place.spot;

  /// The engine's sentence of the labs outside their range, as the last answer for Today had it; null: none, or it may be
  /// another by now. Records shows it, and never asks for it.
  final outside = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    records = Records(widget.engine, widget.profile.id);
    documents = Documents(widget.engine, widget.profile.id);
    more = More(widget.engine, widget.profile.id);
    final RecordsAround(:intake, :profile) = widget;
    corrections = Corrections(records, widget.changes.told, (said) => intake.tell(profile, said));
    widget.place.addListener(_moved);
  }

  @override
  void dispose() {
    widget.place.removeListener(_moved);
    corrections.dispose();
    outside.dispose();
    places.dispose();
    super.dispose();
  }

  void _moved() {
    if (widget.place.spot == _spot) return;
    _spot = widget.place.spot;
    corrections.left();
  }

  /// What saving something of theirs, or being reminded, leads to where these are the made-up records. null: they aren't.
  VoidCallback? get instead => widget.ways?.instead;

  /// Opens the page of a record. Its [title] shows until the record is there.
  void open(BuildContext context, {required int id, required String title}) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      page: (profile) => OneRecordPage(
        profile: profile,
        id: id,
        title: title,
        records: records,
        corrections: corrections,
        lock: widget.lock,
        changes: widget.changes,
      ),
    ),
  );

  /// What one import brought, of what the Timeline has.
  void openAdded(BuildContext context, {required int import}) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      around: this,
      page: (profile) =>
          AddedRecordsPage(profile: profile, import: import, around: this, lock: widget.lock, changes: widget.changes),
    ),
  );

  /// The page of a test.
  void openLab(BuildContext context, {required String labKey, required String name}) => unawaited(
    LabPage.open(
      context,
      profile: widget.profile,
      name: name,
      labKey: labKey,
      labs: Labs(widget.engine, widget.profile.id),
      lock: widget.lock,
      changes: widget.changes,
      phone: widget.phone,
    ),
  );

  /// Who the person is, and how their records are shown; [toRanges]: with their own ranges in sight.
  void openProfile(BuildContext context, {bool toRanges = false}) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      around: this,
      page: (profile) => ProfileFormPage(
        profile: profile,
        more: more,
        corrections: corrections,
        lock: widget.lock,
        changes: widget.changes,
        ways: widget.ways!,
        toRanges: toRanges,
      ),
    ),
  );

  /// All that the person changed in the records.
  void openChanges(BuildContext context) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      around: this,
      page: (profile) => ChangesPage(
        profile: profile,
        more: more,
        corrections: corrections,
        lock: widget.lock,
        changes: widget.changes,
        told: widget.told,
        meds: Meds(widget.engine, widget.profile.id),
        intake: widget.intake,
      ),
    ),
  );

  /// One of the pages behind their initial. That leaves the tab, although these stand over it: what was said there would stand
  /// below them, and Changes has the same Undo itself.
  void openTheirs(PersonPage page) {
    corrections.left();
    switch (page) {
      case PersonPage.changes:
        openChanges(context);
      case PersonPage.export:
        openExport(context);
      case PersonPage.profile:
        openProfile(context);
    }
  }

  /// Saving all of the records as a file.
  void openExport(BuildContext context) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      around: this,
      page: (profile) =>
          ExportPage(profile: profile, more: more, lock: widget.lock, phone: widget.phone, folder: widget.folder),
    ),
  );

  /// The page of one. Its [title] shows until the document is there. From above the tabs too.
  void openDocument(BuildContext context, {required String id, required String title}) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      around: this,
      page: (profile) => DocumentPage(
        profile: profile,
        id: id,
        title: title,
        documents: documents,
        lock: widget.lock,
        changes: widget.changes,
        phone: widget.phone,
        folder: widget.folder,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => RecordsScope(this, child: RecordNotes(child: widget.child));
}
