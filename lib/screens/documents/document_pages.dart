import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../documents.dart';
import '../../engine/answer.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../page.dart';
import 'page_view.dart';

/// A document's pages, one under the other. Each is there as long as it's near the screen (PageOnPaper), so any number of
/// them takes the room of a few.
class DocumentPages extends StatefulWidget {
  const DocumentPages({
    super.key,
    required this.id,
    required this.title,
    required this.count,
    required this.documents,
    required this.lock,
    required this.scroll,
  });
  final String id, title;

  /// How many, as the document's answer has it; null: it's to be asked for.
  final int? count;
  final Documents documents;
  final Lock lock;

  /// The page's that these are in.
  final ScrollController scroll;

  @override
  State<DocumentPages> createState() => _DocumentPagesState();
}

class _DocumentPagesState extends State<DocumentPages> {
  final _looks = PageLooks();

  /// Once known it stays, though the engine forgets it: a document's pages are always as many.
  late int? _counted = widget.count;
  bool _isCounted = false; // the engine has answered, if only that it can't tell
  bool _counts = false;
  Failure? _broken;

  /// Where nobody knows how many there are: the last page that was drawn, and whether the one after it wasn't there.
  int _drawn = 0;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    widget.lock.addListener(_opens);
    // After the first page has asked, which is what the person waits for
    if (_counted == null) WidgetsBinding.instance.addPostFrameCallback((_) => _count());
  }

  @override
  void didUpdateWidget(DocumentPages old) {
    super.didUpdateWidget(old);
    _counted = widget.count ?? _counted;
  }

  @override
  void dispose() {
    widget.lock.removeListener(_opens);
    super.dispose();
  }

  void _opens() {
    if (widget.lock.state == LockState.open && _counted == null && !_isCounted && _broken == null) _count();
  }

  Future<void> _count() async {
    if (!mounted || _counts || widget.lock.state != LockState.open) return;
    _counts = true;
    if (_broken != null) setState(() => _broken = null);
    try {
      var asked = false;
      final counted = await widget.documents.turns.take(() => mounted && widget.lock.state == LockState.open, () {
        asked = true;
        return widget.documents.countPages(widget.id);
      });
      _counted ??= counted;
      _isCounted = asked;
    } catch (error) {
      _broken = Failure(error);
    }
    _counts = false;
    if (mounted) setState(() {});
  }

  void _drew(int n) {
    if (n > _drawn) setState(() => _drawn = n);
  }

  void _isGone() => setState(() => _ended = true);

  @override
  Widget build(BuildContext context) {
    final count = _counted, broken = _broken;
    // Not one that only went wrong: its pages may well be there
    if (count == null && broken != null && (broken.damaged || broken.isFinal && !broken.isGone)) {
      return SliverToBoxAdapter(child: broken.damaged ? Damaged(broken.said) : Said(broken.said));
    }
    final shown = count ?? (_isCounted ? _drawn + (_ended ? 0 : 1) : 1);
    return SliverMainAxisGroup(
      slivers: [
        SliverLayoutBuilder(
          builder: (context, space) => SliverList.builder(
            itemCount: shown,
            itemBuilder: (context, index) => PageOnPaper(
              key: ValueKey(index),
              id: widget.id,
              title: widget.title,
              n: index + 1,
              of: count,
              width: space.crossAxisExtent,
              looks: _looks,
              documents: widget.documents,
              lock: widget.lock,
              scroll: widget.scroll,
              drew: count == null ? _drew : null,
              isGone: count == null && index > 0 ? _isGone : null,
            ),
          ),
        ),
        if (count == null && !_isCounted)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: Look.gap),
              child: switch (broken) {
                // Nothing that moves: the first page is there to be read meanwhile
                null => const Text('Counting the pages…'),
                Failure(isFinal: true, :final said) => Said(said),
                final broken => Broken(broken, tryAgain: () => unawaited(_count())),
              },
            ),
          ),
      ],
    );
  }
}
