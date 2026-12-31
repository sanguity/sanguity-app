/// The one way to open a sheet or a dialog over the app: where the phone asks for less motion, it's there at once and gone at
/// once. Flutter's own hears that of Android alone. test/over_test.dart finds one opened otherwise.
library;

import 'package:material_ui/material_ui.dart' hide LockState;

import '../lock/lock.dart';
import '../motion.dart';

AnimationStyle? _style(BuildContext context) => Motion.isOff(context) ? AnimationStyle.noAnimation : null;

/// A sheet, as high as it needs with large text. One that isn't [dragged] away has something in it that has to be asked about
/// first. [ground] is under its parts, where those are cards. With [until] it closes as that covers the app: for one that
/// only asks which way to go, and says a name.
Future<T?> openSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dragged = true,
  Color? ground,
  Lock? until,
  RouteSettings? settings,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: dragged,
  showDragHandle: dragged ? true : null,
  backgroundColor: ground,
  routeSettings: settings,
  sheetAnimationStyle: _style(context),
  builder: until == null ? builder : (context) => _Until(until, child: Builder(builder: builder)),
);

/// A question, or something to be read. Without [tapBeside] only a button of its own closes it, or Back.
Future<T?> openDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool tapBeside = true,
  RouteSettings? settings,
}) => showDialog<T>(
  context: context,
  barrierDismissible: tapBeside,
  routeSettings: settings,
  animationStyle: _style(context),
  builder: builder,
);

/// Its route goes, unseen, once the lock isn't open any more.
class _Until extends StatefulWidget {
  const _Until(this.lock, {required this.child});
  final Lock lock;
  final Widget child;

  @override
  State<_Until> createState() => _UntilState();
}

class _UntilState extends State<_Until> {
  @override
  void initState() {
    super.initState();
    widget.lock.addListener(_look);
  }

  @override
  void dispose() {
    widget.lock.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final route = ModalRoute.of(context);
    if (widget.lock.state != LockState.open && route != null && route.isActive) route.navigator!.removeRoute(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
