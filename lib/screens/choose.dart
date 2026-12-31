import 'package:material_ui/material_ui.dart';

import 'over.dart';
import 'page.dart';
import 'whole.dart';

/// The largest letters that fit Flutter's calendar and clock on a small phone: larger ones cut "24" to "2", and "AM" to
/// "A".
const _largest = 1.3;

/// The picked day at the top of Flutter's calendar as the app writes one: by itself it leaves out the year.
class _WithYear extends GregorianCalendarDelegate {
  const _WithYear();

  @override
  String formatMediumDate(DateTime date, MaterialLocalizations localizations) => localizations.formatShortDate(date);
}

/// Asks for a day; null: none was chosen. It opens on [from], or on the nearest there is: a file can have any. With larger
/// letters than fit the calendar it's typed.
///
/// [from] is the day the field has, or today where it has none, never another field's: OK alone would take that one.
Future<DateTime?> chooseDay(BuildContext context, DateTime from, {required DateTime first, required DateTime last}) =>
    openDialog<DateTime>(
      context,
      builder: (context) => DatePickerDialog(
        initialDate: from.isBefore(first)
            ? first
            : from.isAfter(last)
            ? last
            : from,
        firstDate: first,
        lastDate: last,
        calendarDelegate: const _WithYear(),
        initialEntryMode: MediaQuery.textScalerOf(context).scale(10) > _largest * 10
            ? DatePickerEntryMode.inputOnly
            : DatePickerEntryMode.calendar,
      ),
    );

/// The next full hour, for a time that's to come: its minutes are seldom to be put right.
TimeOfDay nextHour(DateTime now) => TimeOfDay(hour: (now.hour + 1) % 24, minute: 0);

/// Asks for a time; null: none was chosen. (Typed, "AM" would be cut too, so its letters have a limit.)
Future<TimeOfDay?> chooseTime(BuildContext context, TimeOfDay from) => openDialog<TimeOfDay>(
  context,
  builder: (_) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: _largest,
    child: TimePickerDialog(initialTime: from),
  ),
);

/// A date or a time, chosen from the phone's own way of asking for one.
class Chosen extends StatelessWidget {
  const Chosen({super.key, required this.label, required this.value, required this.choose, this.clear, this.clears});
  final String label;

  /// As the phone writes it, or what it says of none.
  final String value;
  final VoidCallback? choose;

  /// Takes it away again, and what a button for that says.
  final VoidCallback? clear;
  final String? clears;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Group(
        padding: EdgeInsets.zero,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            child: ListTile(title: Text(label), subtitle: Whole(value), onTap: choose),
          ),
        ),
      ),
      if (clear != null)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: clear, child: Text(clears!)),
        ),
    ],
  );
}
