import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import '../phone/page_camera.dart';
import '../phone/phone.dart';
import '../scanning.dart';
import '../when.dart';
import 'adding/add_page.dart' show Foot, WithFoot;
import 'adding/page_photo.dart';
import 'choose.dart';
import 'frame.dart';
import 'page.dart';
import 'scan_screen.dart';
import 'timeline/card.dart';

/// The pages of a scan: how each came out, their order, what the paper is called and its date, and saving them. The camera opens
/// over it at once.
class PagesScreen extends StatefulWidget {
  const PagesScreen(
    this.scan, {
    super.key,
    required this.profile,
    required this.phone,
    required this.camera,
    required this.lock,
    required this.now,
    required this.addFile,
    required this.open,
  });
  final Scan scan;
  final Profile profile;
  final Phone phone;
  final PageCamera Function() camera;
  final Lock lock;
  final DateTime Function() now;

  /// To the phone's file picker instead.
  final VoidCallback addFile;

  /// To the document it was saved as.
  final void Function(String id, String title) open;

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  final _title = TextEditingController();
  DateTime? _day;
  bool _scans = false; // the camera is open
  PhoneFailed? _why; // it can't be
  String? _settings; // why those didn't open

  Scan get _scan => widget.scan;

  @override
  void initState() {
    super.initState();
    _scan.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_takes());
    });
  }

  @override
  void dispose() {
    _scan.removeListener(_changed);
    _title.dispose();
    forgetPhotos();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    OpenPages.holdsUnsaved(context, 'pages', _scan.pages.isNotEmpty || _scan.inScanner, asks: _asks);
    setState(() {});
  }

  /// Before the pages are thrown away. Not while they're being saved: it's a moment, and what came of it is to be seen. Nor under
  /// the phone's own scanner, where nobody would see the question.
  Future<bool> _asks() async {
    if (_scan.step == ScanStep.saving || _scan.inScanner) return false;
    final many = _scan.pages.length;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(many == 1 ? 'Throw this page away?' : 'Throw these $many pages away?'),
            content: Text(many == 1 ? "It isn't saved yet." : "They aren't saved yet."),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Throw away')),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(many == 1 ? 'Keep it' : 'Keep them'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// The camera: for more pages, or for one [again]. Without any page after it there's nothing to do here.
  Future<void> _takes({ScannedPage? again}) async {
    if (_scans) return;
    setState(() {
      _scans = true;
      _why = null;
      _settings = null;
    });
    PhoneFailed? why;
    if (widget.phone.scansItself) {
      try {
        await _scan.takeOwn(at: again);
      } on PhoneFailed catch (e) {
        why = e;
      }
    } else {
      why = await Navigator.push(
        context,
        MaterialPageRoute<PhoneFailed>(
          builder: (_) => ScanScreen(scan: _scan, camera: widget.camera, lock: widget.lock, again: again),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _scans = false;
      _why = why;
    });
    if (why == null && _scan.pages.isEmpty) _close();
  }

  void _close([VoidCallback? then]) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    OpenPages.close(Navigator.of(context), route);
    then?.call();
  }

  Future<void> _openSettings() async {
    try {
      await widget.phone.openSettings();
    } on PhoneFailed catch (e) {
      if (mounted) setState(() => _settings = e.said);
    }
  }

  Future<void> _chooseDay() async {
    final now = widget.now(), today = DateTime(now.year, now.month, now.day);
    final day = await chooseDay(context, _day ?? today, first: DateTime(1900), last: today);
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _delete(ScannedPage page, int n) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Delete page $n?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
        ],
      ),
    );
    if (sure == true && mounted) _scan.delete(page);
  }

  @override
  Widget build(BuildContext context) {
    final many = _scan.pages.length;
    final (name, body) = switch (_scan.step) {
      ScanStep.saved => ('Saved', _saved()),
      _ when many > 0 => (many == 1 ? '1 page' : '$many pages', _pages(many)),
      _ => ('Scan a page', _none()),
    };
    return RecordPage(
      key: ValueKey(many == 0 ? name : 'pages'),
      profile: widget.profile,
      title: name,
      hasNotes: false,
      child: body,
    );
  }

  List<Widget> _whyNot(PhoneFailed why) => [
    Said(_settings ?? why.said),
    if (why is CameraOff) OutlinedButton(onPressed: _openSettings, child: const Text('Open settings')),
  ];

  Widget _none() => WithFoot(
    foot: [
      if (!_scans) ...[
        FilledButton(onPressed: _takes, child: Text(_why == null ? 'Take a photo' : 'Try again')),
        OutlinedButton(onPressed: () => _close(widget.addFile), child: const Text('Add a file')),
      ],
    ],
    children: [
      const Heading('Scan a page'),
      if (_why case final why?) ..._whyNot(why) else if (_scans) const Waiting() else const Text('No pages yet.'),
    ],
  );

  Widget _saved() => WithFoot(
    foot: [
      if (_scan.document case final id?)
        FilledButton(onPressed: () => _close(() => widget.open(id, _scan.title!)), child: const Text('See it')),
      _scan.document == null
          ? FilledButton(onPressed: _close, child: const Text('Done'))
          : OutlinedButton(onPressed: _close, child: const Text('Done')),
    ],
    children: [
      const Heading('Saved'),
      if (_scan.title case final title?) Text(title),
      Text("In ${widget.profile.name}'s documents now. To take it out again: More, then Added files."),
    ],
  );

  Widget _pages(int many) {
    final saves = _scan.step == ScanStep.saving;
    return LayoutBuilder(
      builder: (context, space) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            // While they're being saved nothing here is another's any more
            child: AbsorbPointer(
              absorbing: saves,
              child: LongPage(
                parts: [
                  _one(Heading(many == 1 ? '1 page' : '$many pages')),
                  _one(
                    TextField(
                      controller: _title,
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 200,
                      autofillHints: null,
                      enableIMEPersonalizedLearning: false, // it's of a person's records
                      decoration: const InputDecoration(labelText: 'Title', counterText: ''),
                    ),
                  ),
                  _one(
                    Chosen(
                      label: 'The date on the paper',
                      value: _day == null ? 'Not chosen: today counts' : When(isoDay(_day!)).said(context),
                      choose: () => unawaited(_chooseDay()),
                      clear: _day == null ? null : () => setState(() => _day = null),
                      clears: 'Clear the date',
                    ),
                  ),
                  SliverList.separated(
                    itemCount: many,
                    separatorBuilder: (_, _) => const SizedBox(height: Look.gap),
                    itemBuilder: (context, index) => _page(_scan.pages[index], index + 1, many),
                  ),
                  _one(
                    _scan.isFull
                        ? const Text('One document can have up to $mostPages pages.')
                        : OutlinedButton(onPressed: _takes, child: const Text('Add a page')),
                  ),
                ],
              ),
            ),
          ),
          Foot(
            most: space.maxHeight / 2,
            children: [
              // (here it's seen wherever the page is scrolled to)
              if (_why case final why?) ..._whyNot(why),
              if (_scan.said case final said?) Wrong(said),
              FilledButton(
                onPressed: saves ? null : () => unawaited(_scan.save(title: _title.text, day: _day)),
                child: Text(saves ? 'Saving…' : 'Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  Widget _page(ScannedPage page, int n, int of) => Group(
    key: ObjectKey(page),
    padding: const EdgeInsets.all(8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: Heading('Page $n', small: true)),
        PagePhoto(page, lock: widget.lock, said: 'How page $n came out'),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            _button(Lucide.camera, 'Take page $n again', () => unawaited(_takes(again: page))),
            _button(Lucide.rotateCw, 'Turn page $n', () => _scan.turn(page)),
            if (of > 1) ...[
              _button(Lucide.arrowUp, 'Move page $n up', n == 1 ? null : () => _scan.move(page, -1)),
              _button(Lucide.arrowDown, 'Move page $n down', n == of ? null : () => _scan.move(page, 1)),
            ],
            _button(Lucide.trash2, 'Delete page $n', () => unawaited(_delete(page, n))),
          ],
        ),
      ],
    ),
  );

  Widget _button(Lucide icon, String said, VoidCallback? press) => IconButton(
    onPressed: press,
    tooltip: said,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: Builder(
      builder: (context) => LucideIcon(icon, color: press == null ? Look.of(context).axis : Look.of(context).ink),
    ),
  );
}
