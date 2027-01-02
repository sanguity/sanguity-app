import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../adding.dart';
import '../../doses.dart' show justNow;
import '../../intake.dart';
import '../../last_profile.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../meds.dart' show Med, MedPage, Meds, OwnMed, Taking, TakingDone;
import '../../opening.dart' show Profile;
import '../../phone/page_camera.dart';
import '../../phone/phone.dart' show Phone, stillCopyingSaid;
import '../../scanning.dart';
import '../../typing.dart' show LostTyping, savedSaid;
import '../frame.dart';
import '../over.dart';
import '../pages_screen.dart';
import '../question.dart';
import '../records_around.dart' show RecordsAroundState;
import '../typing/taking_screen.dart';
import '../typing/type_form.dart' show TypeKit;
import '../typing/type_labs_screen.dart';
import '../typing/type_med_screen.dart';
import '../typing/type_sheet.dart';
import '../typing/type_visit_screen.dart';
import 'add_page.dart';
import 'add_sheet.dart';
import 'review.dart' show ifAllergiesCame;
import 'whose.dart';

/// Around the frame: asks what has to be asked of files on their way in, one thing at a time, and opens their pages. Behind
/// the lock, or while a list or a question is up, it waits.
class AddingAround extends StatefulWidget {
  const AddingAround({
    super.key,
    required this.intake,
    required this.pages,
    required this.place,
    required this.last,
    required this.profiles,
    required this.addProfile,
    required this.typing,
    required this.scanning,
    required this.startScan,
    required this.recordsOf,
    required this.bringBack,
    required this.phone,
    required this.camera,
    required this.lock,
    required this.now,
    this.instead,
    this.findHospital,
    required this.child,
  });
  final Intake intake;
  final OpenPages pages;
  final Place place;
  final LastProfile last;
  final List<Profile> profiles;

  /// As Opening's.
  final Future<Profile?> Function(String name, {required String once}) addProfile;

  /// What the forms to type in need, given the way to a medication's page.
  final TypeKit Function(void Function(Profile profile, Med med, {required String said}) openMed) typing;

  final Scanning scanning;
  final Scan Function(Profile profile) startScan;

  /// What opens a record or a document over the tabs; null: they aren't that person's.
  final RecordsAroundState? Function(Profile profile) recordsOf;

  /// To the page about a backup in the place of what's here.
  final VoidCallback bringBack;
  final Phone phone;
  final PageCamera Function() camera;
  final Lock lock;

  /// The phone's clock.
  final DateTime Function() now;

  /// What everything here leads to where the records are the made-up ones: nothing of a person's own is added to those. null:
  /// they aren't.
  final Future<void> Function()? instead;

  /// To the list of hospitals. null: this build can't connect to any.
  final VoidCallback? findHospital;

  /// The frame.
  final Widget child;

  static AddingAroundState of(BuildContext context) => maybeOf(context)!;

  /// null: a page by itself, as in a test.
  static AddingAroundState? maybeOf(BuildContext context) => context.findAncestorStateOfType<AddingAroundState>();

  @override
  State<AddingAround> createState() => AddingAroundState();
}

class AddingAroundState extends State<AddingAround> {
  Intake get _intake => widget.intake;
  bool _asks = false, _looks = false;
  final _later = ValueNotifier<ToAdd?>(null);

  /// The person closed the question about these: a line on the tabs leads to it.
  Listenable get later => _later;

  @override
  void initState() {
    super.initState();
    _intake.addListener(_soon);
    widget.scanning.addListener(_soon);
    widget.pages.top.addListener(_soon);
    widget.pages.typed.addListener(_soon);
    _soon();
  }

  @override
  void dispose() {
    _intake.removeListener(_soon);
    widget.scanning.removeListener(_soon);
    widget.pages.top.removeListener(_soon);
    widget.pages.typed.removeListener(_soon);
    _later.dispose();
    _justAdded?.cancel();
    super.dispose();
  }

  Profile get _shown => Frame.whose(widget.profiles, widget.last);

  void _soon() {
    if (_looks) return;
    _looks = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _looks = false;
        if (mounted) unawaited(_look());
      })
      ..ensureVisualUpdate();
  }

  Future<void> _look() async {
    if (_asks || !_intake.isOpen || widget.pages.top.value is PopupRoute) return;
    final Future<void> Function() next;
    if (_intake.takePicked() case final one?) {
      // (Where they went on to something else meanwhile, the tabs have a line of it)
      if (!_fromPage && (widget.pages.top.value != null || one.profile.person != _shown.person)) return;
      return open(one);
    }
    if (widget.pages.typed.value) return; // they're writing: once that's done with
    if (_kit.note.lost case final it?) {
      next = () => _sayLost(it);
    } else if (_intake.cutShort case final it?) {
      next = () => _sayCutShort(it);
    } else if (widget.scanning.lost case final said?) {
      next = () async {
        if (await _say(said)) widget.scanning.saidLost();
      };
    } else {
      switch (_intake.adding.offered) {
        case final NotCopied it:
          _intake.adding.take();
          next = () => _say(it.said);
        case final FilesToAdd it when it != _later.value:
          next = () => _askWhose(it);
        case _:
          return;
      }
    }
    _asks = true;
    try {
      await next();
    } finally {
      _asks = false;
      if (mounted) _soon();
    }
  }

  /// A notice. Whether the person closed it, and not the app, as for a reminder they tapped: then they may not have read it.
  Future<bool> _tell(WidgetBuilder dialog) async {
    var closed = false;
    await openDialog<void>(
      context,
      settings: OpenPages.told,
      builder: (context) => PopScope<void>(
        onPopInvokedWithResult: (didPop, _) => closed |= didPop,
        child: Builder(builder: dialog),
      ),
    );
    return closed;
  }

  /// Whether the person closed it.
  Future<bool> _say(String said) => _tell((_) => Notice(about: Text(said)));

  /// What was being typed as the app ended.
  Future<void> _sayLost(LostTyping it) async {
    final whose = widget.profiles.where((profile) => profile.id == it.profile).firstOrNull;
    final of = whose != null && widget.profiles.length > 1 ? ' for ${whose.name}' : '';
    final closed = await _say(
      it.wasSaving
          ? 'Sanguity closed while it was saving what you typed$of. Look whether it\'s there before you type it again.'
          : 'Sanguity closed while you were typing something in$of. It wasn\'t saved, so type it again if you still need it.',
    );
    if (closed) _kit.note.said();
  }

  Future<void> _sayCutShort(CutShort it) async {
    final said = it.said, whose = widget.profiles.length > 1 ? ', for ${it.profile.name}' : '';
    final left = it.one?.review?.notes.any((note) => note.open) ?? false;
    var again = false;
    final closed = await _tell(
      (_) => Notice(
        title: it.title == null || said == null ? null : '${it.title!}$whose',
        about: Text(
          it.isAdded
              ? "Sanguity closed while it was adding this. ${said ?? 'It was added'}. In ${it.profile.name}'s records now. ${left ? '$leftOutSaid ' : ''}$ifAllergiesCame To take them out again, $toAddedSaid."
              : said ??
                    'Sanguity stopped while it was reading ${!it.isFetched
                        ? it.title ?? 'a file'
                        : it.title == null
                        ? 'what came from a hospital'
                        : 'what came from ${it.title}'}${whose.replaceFirst(',', '')}. Nothing was saved.',
        ),
        does: !it.isAdded
            ? it.isFetched
                  ? null
                  : 'Pick it again'
            : it.one != null
            ? 'See it'
            : null,
        then: it.one == null && (it.isAdded || it.isFetched) ? null : () => again = true,
      ),
    );
    if (closed) _intake.saidCutShort(it, isAll: !left && !again);
    if (!again || !mounted) return;
    _show(it.profile);
    it.one != null ? open(it.one!) : pick(it.profile);
  }

  /// The tabs show this person, unless a page of somebody's is open over them.
  void _show(Profile profile) {
    if (widget.pages.top.value != null || profile.person == _shown.person) return;
    widget.place.forAnother();
    widget.last.choose(profile.id);
  }

  Future<void> _askWhose(FilesToAdd files) async {
    if (widget.instead case final instead?) {
      _later.value = files; // they wait for the person's own records: here only a line on the tabs leads to them
      return instead();
    }
    final asked = _intake.people;
    final answer = await openSheet<Answer>(
      context,
      settings: OpenPages.everyone,
      builder: (_) => WhoseSheet(profiles: widget.profiles, names: files.names, picked: files.picked),
    );
    // Behind the lock nothing is offered: then it's asked again
    if (!mounted || _intake.adding.offered != files) return;
    switch (answer) {
      case null:
        // Where the people are others by now it was taken away, not put off, and is asked anew
        Set<(int, String)> all(List<Profile> profiles) => {for (final it in profiles) (it.person, it.name)};
        if (setEquals(all(asked), all(_intake.people))) _later.value = files;
        return;
      case Nobody():
        return _intake.refuse();
      case Someone(:final profile):
        return _start(files, profile);
      case SomeoneNew():
        final made = await _makeSomeone();
        if (mounted) made == null ? await _askWhose(files) : _start(files, made);
    }
  }

  void _start(FilesToAdd files, Profile profile) {
    if (_intake.adding.offered != files) return;
    final one = _intake.start(profile);
    _show(profile);
    if (one != null) open(one);
  }

  final _onces = <String, String>{}; // by name, until they're there: the same person isn't made twice

  /// null: they didn't, after all.
  Future<Profile?> _makeSomeone({String? title}) async {
    Profile? made;
    await openDialog<void>(
      context,
      tapBeside: false,
      builder: (_) => SomeoneNewDialog(
        title: title,
        add: (name) async {
          made = await widget.addProfile(name, once: _onces[name] ??= Meds.newOnce());
          if (made != null) _onces.remove(name); // another one of that name is another person
          return made;
        },
      ),
    );
    return made;
  }

  /// Whether this was asked of the made-up records, and led elsewhere.
  bool _isInstead() {
    if (widget.instead case final instead?) {
      unawaited(instead());
      return true;
    }
    return false;
  }

  /// Asks for a name, and shows that person's empty Today.
  Future<void> addPerson() async {
    if (_isInstead()) return;
    if (_asks) return;
    _asks = true;
    try {
      final made = await _makeSomeone(title: addPersonSaid);
      if (made == null || !mounted || !await widget.pages.closeAll() || !mounted) return;
      widget.place.startAfresh();
      widget.last.choose(made.id);
    } finally {
      _asks = false;
      if (mounted) _soon();
    }
  }

  /// The question about what another app sent, that was put off.
  void ask() {
    _later.value = null;
    _soon();
  }

  /// The files whose question was put off, if they're there still.
  FilesToAdd? get waiting => switch (_intake.adding.offered) {
    final FilesToAdd it when it == _later.value => it,
    _ => null,
  };

  Timer? _justAdded;

  /// "+", or one of its ways, chosen already: a second tap on that belongs to the first, as the phone's own picker takes a
  /// moment to come over it.
  Future<void> add([AddWay? way]) async {
    if (_isInstead()) return;
    if (way != null) {
      if (_justAdded?.isActive ?? false) return;
      _justAdded = Timer(justNow, () {});
    }
    final profile = _shown;
    final what =
        way ??
        await openSheet<AddWay>(
          context,
          until: widget.lock,
          ground: Look.of(context).page,
          builder: (_) => AddSheet(profile, findHospital: widget.findHospital),
        );
    if (!mounted) return;
    switch (what) {
      case AddWay.file:
        pick(profile);
      case AddWay.scan:
        _scan(profile);
      case AddWay.type:
        final kind = await openSheet<TypeKind>(context, until: widget.lock, builder: (_) => TypeSheet(profile));
        if (kind != null && mounted) type(kind, profile);
      case null:
    }
  }

  /// The page of a new scan. The pages that aren't saved go with it.
  void _scan(Profile profile) {
    final scan = widget.startScan(profile);
    unawaited(
      RecordPage.push(
        context,
        profile: profile,
        page: (profile) => PagesScreen(
          scan,
          profile: profile,
          phone: widget.phone,
          camera: widget.camera,
          lock: widget.lock,
          now: widget.now,
          addFile: () => pick(profile),
          open: (id, title) => _openDocument(profile, id, title),
        ),
      ).whenComplete(scan.giveUp),
    );
  }

  void _openDocument(Profile profile, String id, String title) =>
      _inRecords(profile, (around, context) => around.openDocument(context, id: id, title: title));

  /// Over that person's tabs.
  void _inRecords(Profile profile, void Function(RecordsAroundState around, BuildContext context) opens) {
    _show(profile);
    // (another person's tabs are there with the next frame)
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final around = widget.recordsOf(profile), at = around?.context;
        if (at != null && at.mounted) opens(around!, at);
      })
      ..ensureVisualUpdate();
  }

  TypeKit get _kit => widget.typing(_openMed);

  /// To the form for one of these.
  void type(TypeKind kind, [Profile? profile]) {
    if (_isInstead()) return;
    unawaited(
      RecordPage.push(
        context,
        profile: profile ?? _shown,
        page: (profile) => switch (kind) {
          TypeKind.labs => TypeLabsScreen(profile: profile, kit: _kit),
          TypeKind.visit => TypeVisitScreen(profile: profile, kit: _kit),
          TypeKind.med => TypeMedScreen(profile: profile, kit: _kit),
        },
      ).whenComplete(_kit.note.clear),
    );
  }

  void _openMed(Profile profile, Med med, {required String said}) {
    _show(profile);
    if (profile.person != _shown.person) return _intake.tell(profile, savedSaid); // another's tabs are there
    widget.place.openMed(profile, med, said: said);
  }

  /// To the form for a change of a medication of the person's own, from its page.
  Future<void> changeMed(
    Profile profile,
    OwnMed own,
    void Function(Med med, List<String> notes, {required bool isOver}) saved, {
    bool stops = false,
  }) => RecordPage.push(
    context,
    profile: profile,
    page: (profile) => TypeMedScreen(profile: profile, kit: _kit, own: own, stops: stops, saved: saved),
  ).whenComplete(_kit.note.clear);

  /// To the form that a medication of the records isn't taken any more, or is again.
  Future<void> takeMed(
    Profile profile,
    Med med,
    Taking taking, {
    required Future<MedPage> Function() read,
    required SendTaking send,
    required void Function(TakingDone done, {required bool isOver}) saved,
  }) => RecordPage.push(
    context,
    profile: profile,
    page: (profile) =>
        TakingScreen(profile: profile, kit: _kit, med: med, taking: taking, read: read, send: send, saved: saved),
  ).whenComplete(_kit.note.clear);

  bool _fromPage = false; // what's picked was asked for on a page: its own then opens wherever that one was

  void pick(Profile profile, {bool fromPage = false}) {
    if (_isInstead()) return;
    _fromPage = fromPage;
    if (_intake.pick(profile) || !_intake.isOpen) return;
    _intake.adding.offered is FilesToAdd ? ask() : unawaited(_say(stillCopyingSaid)); // sent ones go first
  }

  final _opened = <OneImport>{};

  void open(OneImport one) {
    if (!_opened.add(one)) return;
    unawaited(
      RecordPage.push(
        context,
        profile: one.profile,
        page: (profile) => AddPage(
          one,
          profile: profile,
          now: widget.now,
          pickAnother: () => pick(profile, fromPage: true),
          seeNew: (import) => _inRecords(profile, (around, context) => around.openAdded(context, import: import)),
          openDocument: (id, title) => _openDocument(profile, id, title),
          bringBack: widget.bringBack,
        ),
      ).whenComplete(() {
        _opened.remove(one);
        _intake.left(one);
      }),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A row of a list or a sheet with an icon on a ground of its own.
class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key});
  final Widget icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Look.of(context).selected, borderRadius: Look.iconCorner),
    child: SizedBox.square(dimension: 44, child: Center(child: icon)),
  );
}
