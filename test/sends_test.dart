import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Whatever could send something, take the certificate of a machine on trust, or have a test's way in.
final _sends = RegExp(
  r'HttpClient|Socket|InternetAddress|HttpOverrides|badCertificateCallback|connectionFactory|SecurityContext|NetworkImage|'
  r'Image\.network|NetworkAssetBundle|WebView|RawDatagram|package:http|dart:_http',
);
final _address = RegExp(r'''(?:https?|wss?|ftp)://[^\s'"]+''', caseSensitive: false);

/// The addresses lib may have. Nothing is sent to any of them by the app itself.
const _known = {
  'lib/example.dart': [
    'https://github.com/sanguity/sanguity/blob/main/docs/fhir-export.md#record-kinds', // names of lists of codes
    'http://loinc.org',
    'http://hl7.org/fhir/sid/cvx',
  ],
  'lib/phone/phone.dart': ['https://medlineplus.gov/'], // the phone's browser opens it
  'lib/hospital/connection.dart': [
    r'https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4',
  ], // only in a build for trying
};
const _sender = 'lib/hospital/sender.dart';

void main() {
  final all = {
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart')) file.path: file.readAsStringSync(),
  };

  test('one place sends, and no other', () {
    expect(all.keys, contains(_sender));
    expect([
      for (final MapEntry(:key, :value) in all.entries)
        if (key != _sender)
          for (final found in _sends.allMatches(value)) '$key: ${found[0]}',
    ], isEmpty);
    expect(_sends.allMatches(all[_sender]!).map((found) => found[0]).toSet(), {'HttpClient'});
  });

  test('no address of a machine but those named here', () {
    final found = <String, Set<String>>{};
    for (final MapEntry(:key, :value) in all.entries) {
      for (final one in _address.allMatches(value)) {
        (found[key] ??= {}).add(one[0]!);
      }
    }
    expect(found, {for (final MapEntry(:key, :value) in _known.entries) key: value.toSet()});
  });

  test("Epic's practice server is only in a build that's for trying", () {
    final said = all['lib/hospital/connection.dart']!;
    expect('fhir.epic.com'.allMatches(said), hasLength(1));
    expect(
      said,
      matches(RegExp(r"bool\.fromEnvironment\('EPIC_PRACTICE'\)\s*\?\s*'https://fhir\.epic\.com/[^']+'\s*:\s*'';")),
    );
  });

  test('what would send is found', () {
    for (final one in [
      'HttpClient()',
      'RawSocket.connect',
      "Image.network('x')",
      'SecureSocket.connect',
      'WebSocket.connect',
    ]) {
      expect(_sends.hasMatch(one), isTrue, reason: one);
    }
    expect(_address.hasMatch("Uri.parse('https://evil.example')"), isTrue);
  });
}
