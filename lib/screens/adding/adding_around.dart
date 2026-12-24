import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../../adding.dart';
import '../../intake.dart';
import '../../last_profile.dart';
import '../../look.dart';
import '../../meds.dart' show Meds;
import '../../opening.dart' show Profile;
import '../../phone/phone.dart' show stillCopyingSaid;
import '../frame.dart';
import 'add_page.dart';
import 'add_sheet.dart';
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
    required this.child,
  });
  final Intake intake;
  final OpenPages pages;
  final Place place;
  final LastProfile last;
  final List<Profile> profiles;

  /// As Opening's.
  final Future<Profile?> Function(String name, {required String once}) addProfile;

  /// The frame.
  final Widget child;

  static AddingAroundState of(BuildContext context) => context.findAncestorStateOfType<AddingAroundState>()!;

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
    widget.pages.top.addListener(_soon);
    widget.pages.typed.addListener(_soon);
    _soon();
  }

  @override
  void dispose() {
    _intake.removeListener(_soon);
    widget.pages.top.removeListener(_soon);
    widget.pages.typed.removeListener(_soon);
    _later.dispose();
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
    if (_intake.cutShort case final it?) {
      next = () => _sayCutShort(it);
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

  Future<void> _say(String said) => showDialog<void>(
    context: context,
    routeSettings: OpenPages.told,
    builder: (context) => AlertDialog(
      scrollable: true,
      content: Text(said),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );

  Future<void> _sayCutShort(CutShort it) async {
    final said = it.said, whose = widget.profiles.length > 1 ? ', for ${it.profile.name}' : '';
    final again = await showDialog<bool>(
      context: context,
      routeSettings: OpenPages.told,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: it.title == null || said == null ? null : Text('${it.title!}$whose'),
        content: Text(
          said ??
              'Sanguity stopped while it was reading ${it.title ?? 'a file'}${whose.replaceFirst(',', '')}. Nothing was saved.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pick it again')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('OK')),
        ],
      ),
    );
    _intake.saidCutShort(it);
    if (again != true || !mounted) return;
    _show(it.profile);
    pick(it.profile);
  }

  /// The tabs show this person, unless a page of somebody's is open over them.
  void _show(Profile profile) {
    if (widget.pages.top.value != null || profile.person == _shown.person) return;
    widget.place.endSearch();
    widget.last.choose(profile.id);
  }

  Future<void> _askWhose(FilesToAdd files) async {
    final asked = _intake.people;
    final answer = await showModalBottomSheet<Answer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      routeSettings: OpenPages.everyone,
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
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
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

  /// Asks for a name, and shows that person's empty Overview.
  Future<void> addPerson() async {
    if (_asks) return;
    _asks = true;
    try {
      final made = await _makeSomeone(title: addPersonSaid);
      if (made == null || !mounted || !await widget.pages.closeAll() || !mounted) return;
      widget.place.endSearch();
      widget.last.choose(made.id);
      widget.place.open(null);
      widget.place.show(FrameTab.overview);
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

  /// "+"
  Future<void> add() async {
    final profile = _shown;
    final what = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AddSheet(profile),
    );
    if (what == true && mounted) pick(profile);
  }

  bool _fromPage = false; // what's picked was asked for on a page: its own then opens wherever that one was

  void pick(Profile profile, {bool fromPage = false}) {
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
          pickAnother: () => pick(profile, fromPage: true),
          seeLabs: () => _go(profile, () => widget.place.show(FrameTab.labs)),
          makeBackup: () => _go(profile, () => widget.place.open(MorePage.backups)),
        ),
      ).whenComplete(() {
        _opened.remove(one);
        _intake.left(one);
      }),
    );
  }

  void _go(Profile profile, VoidCallback where) {
    _show(profile);
    where();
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
    decoration: BoxDecoration(color: Look.of(context).selected, borderRadius: Look.corner),
    child: SizedBox.square(dimension: 44, child: Center(child: icon)),
  );
}
