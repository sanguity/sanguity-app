import 'package:material_ui/material_ui.dart';

import '../icon.dart';
import '../look.dart';
import '../lucide.dart';
import '../when.dart';

/// A record or a document in a list: its icon, its title, the line under it and its day. A tap opens its page.
class DatedRow extends StatelessWidget {
  const DatedRow({
    super.key,
    this.icon,
    this.colour,
    this.kind = '',
    required this.title,
    this.under = '',
    required this.day,
    this.hasYear = true,
    required this.open,
  });
  final Lucide? icon;
  final Color? colour;

  /// What the [icon] says, for a screen reader; empty where [under] has it.
  final String kind;
  final String title, under;
  final When day;

  /// Whether the day's year is written: not below its month.
  final bool hasYear;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context);
    final said = Text(hasYear ? day.said(context) : day.short(context), style: styles.textTheme.bodySmall);
    // With large text there's no room beside the title
    final below = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [if (kind.isNotEmpty) kind, title, if (under.isNotEmpty) under, day.full(context)].join('\n'),
      hint: 'Opens its page',
      onTap: open,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              if (icon case final icon?) LucideIcon(icon, color: colour),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: styles.listTileTheme.titleTextStyle),
                    if (under.isNotEmpty) Text(under, style: styles.textTheme.bodySmall),
                    if (below) said,
                  ],
                ),
              ),
              if (!below) said,
            ],
          ),
        ),
      ),
    );
  }
}
