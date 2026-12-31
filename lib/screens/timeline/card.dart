import 'package:material_ui/material_ui.dart';

import '../../look.dart';

/// Parts below each other as a page's (PageBody), for more than fits a screen many times over: each is made as it comes.
class LongPage extends StatelessWidget {
  const LongPage({super.key, this.controller, required this.parts});
  final ScrollController? controller;

  /// Slivers.
  final List<Widget> parts;

  /// What's left free over the first.
  static const top = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final beside = (space.maxWidth - Look.widest) / 2;
      return CustomScrollView(
        controller: controller,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              beside > Look.edge ? beside : Look.edge,
              top,
              beside > Look.edge ? beside : Look.edge,
              24 - Look.gap,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                for (final part in parts)
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: Look.gap),
                    sliver: part,
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// A Group whose rows are made as they come.
class LongGroup extends StatelessWidget {
  const LongGroup({super.key, this.padding = EdgeInsets.zero, required this.count, required this.row});
  final EdgeInsets padding;
  final int count;
  final Widget Function(BuildContext context, int index) row;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return DecoratedSliver(
      decoration: ShapeDecoration(
        color: look.surface,
        shadows: look.shadow,
        shape: const RoundedRectangleBorder(borderRadius: Look.card),
      ),
      sliver: SliverPadding(
        padding: padding,
        // (a Material of its own, for a tap to show on: the page's is under the card)
        sliver: SliverList.builder(
          itemCount: count,
          itemBuilder: (context, index) => Material(type: MaterialType.transparency, child: row(context, index)),
        ),
      ),
    );
  }
}
