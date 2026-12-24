import 'package:material_ui/material_ui.dart';

/// The largest letters that fit Flutter's calendar and clock on a small phone: larger ones cut "24" to "2", and "AM" to "A".
const _largest = 1.3;

/// Asks for a day; null: none was chosen. With larger letters than fit the calendar it's typed.
Future<DateTime?> chooseDay(BuildContext context, DateTime from, {required DateTime first, required DateTime last}) =>
    showDatePicker(
      context: context,
      initialDate: from,
      firstDate: first,
      lastDate: last,
      initialEntryMode: MediaQuery.textScalerOf(context).scale(10) > _largest * 10
          ? DatePickerEntryMode.inputOnly
          : DatePickerEntryMode.calendar,
    );

/// Asks for a time; null: none was chosen. (Typed, "AM" would be cut too, so its letters have a limit.)
Future<TimeOfDay?> chooseTime(BuildContext context, TimeOfDay from) => showTimePicker(
  context: context,
  initialTime: from,
  builder: (_, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: _largest, child: child!),
);
