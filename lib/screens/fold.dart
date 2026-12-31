import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../look.dart';
import '../lucide.dart';
import '../motion.dart';
import 'page.dart';
import 'whole.dart';

/// A card with one line, which a tap opens and closes the rest with. It stays as the person left it for as long as the page is
/// open. What warns is never in one that's closed.
class Fold extends StatefulWidget {
  const Fold(
    this.title, {
    super.key,
    this.isOpen = false,
    this.wish,
    this.staysOpen = false,
    this.open,
    this.under,
    this.padding = const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, Look.edge),
    required this.child,
  });
  final String title;

  /// Whether it's open to begin with. It also opens as this becomes true, at once, so that something in it can be brought into
  /// sight in the same frame. It never closes by this: only a tap does that.
  final bool isOpen;

  /// Somebody's wish to have it open, if there's one: as with [isOpen], and again with each other one, also where a tap closed it
  /// after the last.
  final Object? wish;

  /// As long as this is so it's open, as with [isOpen], and nothing closes it: something in it has to be seen.
  final bool staysOpen;

  /// The titles of those that are open on the page, which keeps them: a fold made anew, as after an answer that didn't come, is
  /// as it was then.
  final Set<String>? open;

  /// A smaller line under the title, in sight all the time.
  final String? under;

  /// Around what's in it: rows that have the card's edges themselves need none at the sides.
  final EdgeInsets padding;

  /// What's in it, made only while it's open.
  final WidgetBuilder child;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late bool _isOpen =
      widget.isOpen || widget.wish != null || widget.staysOpen || (widget.open?.contains(widget.title) ?? false);
  late final _opens = AnimationController(vsync: this, duration: Motion.quick, value: _isOpen ? 1 : 0);
  late final _part = _opens.drive(CurveTween(curve: Motion.curve));

  /// In a list whose rows go as they're scrolled away too.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _keep();
  }

  void _keep() => _isOpen ? widget.open?.add(widget.title) : widget.open?.remove(widget.title);

  @override
  void didUpdateWidget(Fold old) {
    super.didUpdateWidget(old);
    final isWished = widget.wish != null && !identical(widget.wish, old.wish);
    if (!isWished && !(widget.isOpen && !old.isOpen) && !(widget.staysOpen && !old.staysOpen)) return;
    _isOpen = true;
    _keep();
    _opens.value = 1;
  }

  @override
  void dispose() {
    _opens.dispose();
    super.dispose();
  }

  void _turn() {
    setState(() => _isOpen = !_isOpen);
    _keep();
    if (Motion.isOff(context)) {
      _opens.value = _isOpen ? 1 : 0;
    } else {
      unawaited(_isOpen ? _opens.forward() : _opens.reverse());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Group(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              header: true,
              button: widget.staysOpen ? null : true,
              expanded: widget.staysOpen ? null : _isOpen,
              child: InkWell(
                onTap: widget.staysOpen ? null : _turn,
                child: Padding(
                  padding: const EdgeInsets.all(Look.edge),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Whole(widget.title, style: Look.of(context).smallHeading),
                            if (widget.under case final under?)
                              Whole(under, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      if (!widget.staysOpen)
                        RotationTransition(
                          turns: _part.drive(Tween(begin: 0, end: .5)),
                          child: const LucideIcon(Lucide.chevronDown),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _opens,
            builder: (context, _) => _opens.isDismissed
                ? const SizedBox.shrink()
                : SizeTransition(
                    sizeFactor: _part,
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(padding: widget.padding, child: widget.child(context)),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
