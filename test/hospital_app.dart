import 'package:sanguity_app/hospital/connection.dart';
import 'package:sanguity_app/hospitals.dart';

// Made-up hospitals and connections, for the tests and the pictures of their pages.

Hospital _of(String name, String? site, String city, String state) =>
    (name: name, site: site, city: city, state: state, server: Uri.parse('https://fhir.${name.length}.example/R4'));

final willowbrook = _of('Willowbrook Health', 'Willowbrook Clinic', 'Omaha', 'NE');
final lakeside = _of("Lakeside Children's Hospital", null, 'Des Moines', 'IA');
final noTown = _of('Willow Community Health', null, '', '');
final stateOnly = _of('Willows of the Plains', null, '', 'IA');
final practice = _of('Practice hospital', null, '', '');

/// Of 120 letters.
final longest = _of(
  'The Bartholomew and Wilhelmina Featherstonehaugh Memorial Regional Medical Center and Affiliated Clinics of Lower '
      'Nebrask',
  'Featherstonehaugh Otorhinolaryngology and Gastroenterology Associates',
  'Saint Bartholomew on the Missouri',
  'NE',
);

/// Friday, January 1, 2027, in the morning.
final now = DateTime(2027, 1, 1, 9, 30);
final thisMorning = DateTime(2027, 1, 1, 9, 12), tuesday = DateTime(2026, 12, 29, 18);

Connection at(
  Hospital hospital, {
  String name = 'Maya Fairweather',
  DateTime? lastGood,
  DateTime? until,
  bool signInNeeded = false,
}) => Connection(
  hospital: hospital,
  patient: 'p1',
  name: name,
  born: DateTime(1987, 9, 12),
  until: until,
  lastGood: lastGood,
  staysConnected: !signInNeeded,
  signInNeeded: signInNeeded,
);
