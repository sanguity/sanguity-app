/// The one way to open a sheet or a dialog over the app: where the phone asks for less motion, it's there at once and gone at
/// once. Flutter's own hears that of Android alone. test/over_test.dart finds one opened otherwise.
library;

import 'package:material_ui/material_ui.dart';

import '../motion.dart';

AnimationStyle? _style(BuildContext context) => Motion.isOff(context) ? AnimationStyle.noAnimation : null;

/// A sheet, as high as it needs with large text. One that isn't [dragged] away has something in it that has to be asked about
/// first. [ground] is under its parts, where those are cards.
Future<T?> openSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dragged = true,
  Color? ground,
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
  builder: builder,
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
