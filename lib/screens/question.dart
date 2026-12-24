import 'package:material_ui/material_ui.dart';

import '../look.dart';
import 'page.dart';
import 'whole.dart';

/// Every question of the app: what changes nothing comes first and is "Cancel", and last what's asked about, named by what it
/// does. In one order everywhere, as a hand learns where the safe one is. test/question_test.dart finds one made otherwise.
class Question extends StatelessWidget {
  const Question({
    super.key,
    required this.title,
    this.about,
    required this.does,
    required this.yes,
    required this.no,
    this.loses = false,
    this.isLate = false,
  });
  final String title;

  /// What it's about: words, or a field.
  final Widget? about;

  /// The words of the button that does it.
  final String does;

  /// null: not just now.
  final VoidCallback? yes, no;

  /// Whether something goes with it. What does it then takes no tap in the first second: a second tap on what asked, by a hand
  /// that shakes, would else be a yes to a question nobody has read.
  final bool loses;

  /// Whether it's as late where nothing goes with it.
  final bool isLate;

  /// Whether to do it. Back and a tap beside it are a no. [about] is said in as many parts.
  static Future<bool> ask(
    BuildContext context, {
    required String title,
    List<String> about = const [],
    required String does,
    bool loses = false,
    bool isLate = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => Question(
          title: title,
          about: about.isEmpty ? null : _parts(about),
          does: does,
          yes: () => Navigator.pop(context, true),
          no: () => Navigator.pop(context, false),
          loses: loses,
          isLate: isLate,
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final button = TextButton(
      style: loses ? TextButton.styleFrom(foregroundColor: Look.of(context).crit) : null,
      onPressed: yes,
      child: Text(does, textAlign: TextAlign.center),
    );
    return AlertDialog(
      scrollable: true,
      insetPadding: _around(context),
      title: Whole(title),
      content: about,
      actionsOverflowButtonSpacing: _apart,
      actions: [
        TextButton(onPressed: no, child: const Text('Cancel')),
        loses || isLate ? Late(child: button) : button,
      ],
    );
  }
}

/// Between two buttons that are over each other, as they are with large letters.
const _apart = 8.0;

/// Beside a question: with large letters no more than a page has, so that more of what's said is in sight. null: as usual.
EdgeInsets? _around(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 24 ? const EdgeInsets.all(Look.edge) : null;

Widget _parts(List<String> said) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  spacing: 8,
  children: [for (final part in said) Whole(part)],
);

/// Something to be read, which asks nothing: "OK" closes it, and comes first as a question's "Cancel" does. [does] is a way on
/// from it.
class Notice extends StatelessWidget {
  const Notice({super.key, this.title, required this.about, this.ok = 'OK', this.closed, this.does, this.then})
    : assert((does == null) == (then == null));
  final String? title;
  final Widget about;
  final String ok;

  /// Once it was closed with [ok], and once with [does].
  final VoidCallback? closed;
  final String? does;
  final VoidCallback? then;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: _around(context),
    title: switch (title) {
      final title? => Whole(title),
      null => null,
    },
    content: about,
    actionsOverflowButtonSpacing: _apart,
    actions: [
      TextButton(
        onPressed: () {
          Navigator.pop(context);
          closed?.call();
        },
        child: Text(ok),
      ),
      if (does case final does?)
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            then!();
          },
          child: Text(does, textAlign: TextAlign.center),
        ),
    ],
  );
}
