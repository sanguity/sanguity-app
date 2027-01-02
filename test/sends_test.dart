import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Whatever could send something, take the certificate of a machine on trust, or have a test's way in.
final _sends = RegExp(
  r'HttpClient|Socket|InternetAddress|HttpOverrides|badCertificateCallback|connectionFactory|SecurityContext|NetworkImage|'
  r'Image\.network|NetworkAssetBundle|WebView|RawDatagram|package:http|dart:_http',
);

/// The same in the app's own Kotlin, Java, Swift and C, and what starts another program. Having the phone's browser open a page isn't
/// that, nor is Apple's own sheet for signing in.
final _nativeSends = RegExp(
  r'java\.net\b|javax\.net\b|android\.net\.(?!Uri\b)|android\.webkit|\w*Socket\w*|URLConnection|openConnection|openStream|InetAddress|'
  r'OkHttp|Cronet|HttpEngine|HttpClient|DownloadManager|WebView|ProcessBuilder|getRuntime|'
  r'URLSession|URLRequest\(|URLProtocol|CFNetwork|CF\w*Stream\w*|getStreamsToHost|NWConnection|NWListener|import Network|SFSafari\w*|'
  r'AVPlayer|AsyncImage|(?:Data|String|Dictionary|Array|XMLParser)\(contentsOf:|'
  r'sys/socket\.h|netinet/|arpa/|netdb\.h|curl|'
  r'\b(?:socket|connect|sendto|sendmsg|getaddrinfo|gethostbyname\w*|popen|system|v?fork|exec[vl]\w*|posix_spawnp?|dlopen|dlsym|syscall)\s*\(',
);

/// What's there of that, and sends nothing.
const _nativeKnown = {
  'android/app/src/main/cpp/reader.c': {
    'dlopen(',
    'dlsym(',
    'syscall(',
  }, // the reader's Python, and memory for a page
  'android/app/src/main/cpp/seal.c': {'syscall('}, // the seal
  'ios/Runner/Eyes.swift': {
    'Data(contentsOf:',
  }, // files on the phone, here and below
  'ios/Runner/PhoneAdding.swift': {'Data(contentsOf:'},
  'ios/Runner/PhoneReminders.swift': {'Data(contentsOf:'},
};
final _isNative = RegExp(r'\.(?:kt|java|swift|cc?|cpp|hp*|mm?)$');
final _notOurs = RegExp(
  r'/(?:test|build|Pods|ephemeral|\.\w+)/|GeneratedPluginRegistrant',
); // tests, and what a build makes
final _address = RegExp(
  r'''(?:https?|wss?|ftp)://[^\s'"]+''',
  caseSensitive: false,
);

/// The addresses lib may have. Nothing is sent to any of them by the app itself.
const _known = {
  'lib/example.dart': [
    'https://github.com/sanguity/sanguity/blob/main/docs/fhir-export.md#record-kinds', // names of lists of codes
    'http://loinc.org',
    'http://hl7.org/fhir/sid/cvx',
  ],
  'lib/phone/phone.dart': [
    'https://medlineplus.gov/',
  ], // the phone's browser opens it
  'lib/hospital/connection.dart': [
    r'https://fhir.epic.com/interconnect-fhir-oauth/api/FHIR/R4',
  ], // only in a build for trying
  'lib/hospital/phone_side.dart': [
    'https://sanguity.com/app/connected',
  ], // a hospital's page leads back to it, and Android gives it to the app
};

/// The addresses the phones' own parts may have: the phone's browser opens them.
const _nativeAddresses = {
  'android/app/src/main/kotlin/com/sanguity/app/MainActivity.kt': {
    'https://medlineplus.gov/',
    'https://github.com/sanguity/sanguity-app/issues',
  },
  'ios/Runner/AppDelegate.swift': {
    'https://medlineplus.gov/',
    'https://github.com/sanguity/sanguity-app/issues',
  },
};
const _sender = 'lib/hospital/sender.dart';

void main() {
  final all = {
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart')) file.path: file.readAsStringSync(),
  };

  final native = {
    for (final folder in ['android', 'ios'])
      for (final file in Directory(
        folder,
      ).listSync(recursive: true, followLinks: false).whereType<File>())
        if (_isNative.hasMatch(file.path) && !_notOurs.hasMatch(file.path))
          file.path: file.readAsStringSync(),
  };

  Map<String, Set<String>> found(RegExp what, Map<String, String> files) => {
    for (final MapEntry(:key, :value) in files.entries)
      if (what.hasMatch(value))
        key: {for (final one in what.allMatches(value)) one[0]!},
  };

  test("nothing in the phones' own parts sends", () {
    expect(
      native.keys,
      containsAll([
        ..._nativeKnown.keys,
        ..._nativeAddresses.keys,
        'android/app/src/main/kotlin/com/sanguity/app/SigningIn.kt',
      ]),
    );
    expect(found(_nativeSends, native), _nativeKnown);
    expect(found(_address, native), _nativeAddresses);
  });

  test('one place sends, and no other', () {
    expect(all.keys, contains(_sender));
    expect([
      for (final MapEntry(:key, :value) in all.entries)
        if (key != _sender)
          for (final found in _sends.allMatches(value)) '$key: ${found[0]}',
    ], isEmpty);
    expect(_sends.allMatches(all[_sender]!).map((found) => found[0]).toSet(), {
      'HttpClient',
    });
  });

  test('no address of a machine but those named here', () {
    final found = <String, Set<String>>{};
    for (final MapEntry(:key, :value) in all.entries) {
      for (final one in _address.allMatches(value)) {
        (found[key] ??= {}).add(one[0]!);
      }
    }
    expect(found, {
      for (final MapEntry(:key, :value) in _known.entries) key: value.toSet(),
    });
  });

  test("Epic's practice server is only in a build that's for trying", () {
    final said = all['lib/hospital/connection.dart']!;
    expect('fhir.epic.com'.allMatches(said), hasLength(1));
    expect(
      said,
      matches(
        RegExp(
          r"bool\.fromEnvironment\('EPIC_PRACTICE'\)\s*\?\s*'https://fhir\.epic\.com/[^']+'\s*:\s*'';",
        ),
      ),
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
    for (final one in [
      'import java.net.URL',
      'import android.net.ConnectivityManager',
      'LocalSocket()',
      'url.openConnection()',
      'URLSession.shared.dataTask(with: page)',
      'NWConnection(host: host, port: 443, using: .tls)',
      'try Data(contentsOf: page)',
      'connect(s, to, size)',
      '#include <sys/socket.h>',
      'popen("x", "r")',
      'Runtime.getRuntime().exec("x")',
    ]) {
      expect(_nativeSends.hasMatch(one), isTrue, reason: one);
    }
    for (final one in [
      'import android.net.Uri',
      'NEVER(connect)',
      'ASWebAuthenticationSession(url: url',
      'page.connected(x)',
    ]) {
      expect(_nativeSends.hasMatch(one), isFalse, reason: one);
    }
    expect(_address.hasMatch("Uri.parse('https://evil.example')"), isTrue);
  });
}
