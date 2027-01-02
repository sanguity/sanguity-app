import 'package:material_ui/material_ui.dart';

import '../../hospital/whose.dart';
import '../../hospitals.dart';
import '../../opening.dart' show Profile;
import '../../when.dart';

const noTownSaid = 'No town given';
const findHospitalSaid = 'Find my hospital', hospitalsSaid = 'Hospitals';
const whatWasSentSaid = 'What was sent';
const signInAgainToSaid = 'Sign in again to update', signInAgainButtonSaid = 'Sign in again';

/// Where the records are fetched only once, which "connected" alone wouldn't say.
const onlyOnceSaid = "Newer records don't come by themselves yet.";

/// Of a hospital whose records came and aren't fetched again in this version.
/// [whose]: as [ownerSaid].
String alreadyHereSaid(Hospital hospital, String whose) =>
    '$whose records from ${nameOf(hospital)} are already here. Updating them comes with a later version.';

/// Whoever reads it is called "you" where they're the [only] one here; else it can be a parent, and the person's name is said.
String ownerSaid(Profile profile, {required bool only}) => only ? 'Your' : "${profile.name}'s";

/// Said on Today once it's so.
const connectAgainSaid = 'After bringing back a backup, hospitals have to be connected again.';

/// What it's called, on one line.
String nameOf(Hospital hospital) => oneLine(hospital.name);

/// "Omaha, NE"; of some hospitals the list has no place at all.
String placeOf(Hospital hospital) {
  final place = [hospital.city, hospital.state].map(oneLine).where((part) => part.isNotEmpty).join(', ');
  return place.isEmpty ? noTownSaid : place;
}

/// "9:12 AM" today, "Tuesday" in the week before, or else the day.
String agoSaid(BuildContext context, DateTime at, DateTime now) {
  final day = DateTime.utc(at.year, at.month, at.day), today = DateTime.utc(now.year, now.month, now.day);
  return switch (today.difference(day).inDays) {
    0 => TimeOfDay.fromDateTime(at).format(context),
    >= 1 && < 7 => When.onDay(at).full(context).split(',').first,
    _ => When.onDay(at).said(context),
  };
}

/// "Jan 2", or with its year where that's another one.
String dayShort(BuildContext context, DateTime at, DateTime now) =>
    at.year == now.year ? When.onDay(at).short(context) : When.onDay(at).said(context);

/// With a large letter at its beginning.
String capital(String said) => said.isEmpty ? said : '${said[0].toUpperCase()}${said.substring(1)}';
