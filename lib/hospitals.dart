/// The hospitals a person can look for, by name or town, and their servers. The list comes with the app, so nobody is asked and
/// nobody hears what's typed. scripts/make_hospitals.py makes it, and says at its top what the file is like.
///
/// It's read when something is first asked, away from the screen's own isolate, and stays as long as its [Hospitals].
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

const _file = 'assets/hospitals.Z'; // packed as .gz is
const _most = 50;

const noHospitalsSaid = "The list of hospitals couldn't be read. Try again.";

/// The list is missing or damaged. That isn't the same as a hospital that isn't on it.
class NoHospitals implements Exception {
  const NoHospitals();

  /// For the person to read.
  String get said => noHospitalsSaid;
}

/// [city] and [state], in its short form, can be empty.
typedef Hospital = ({String name, String city, String state, Uri server});

/// Everything here throws [NoHospitals] where the list can't be read, and tries anew when asked again.
class Hospitals {
  Hospitals([AssetBundle? from]) : _from = from ?? rootBundle;

  final AssetBundle _from;
  Future<_All>? _all;

  /// Those where each word of [typed] begins a word of the name, the city or the state. First the ones whose name begins with
  /// all of it, then as the list has them: the top organisations before their sites, each by name. 50 at most, and whether
  /// there are more.
  Future<({List<Hospital> found, bool more})> find(String typed) async => (await _open()).find(_plain(typed));

  /// The server of the list that [address] is at or below, or null. Only what has one may be sent anything.
  Future<Uri?> serverOf(Uri address) async => (await _open()).serverOf(address);

  Future<bool> isKnown(Uri address) async => await serverOf(address) != null;

  Future<_All> _open() async {
    final all = _all ??= _read();
    try {
      return await all;
    } catch (_) {
      if (identical(_all, all)) _all = null;
      throw const NoHospitals();
    }
  }

  Future<_All> _read() async => _away(Uint8List.sublistView(await _from.load(_file)));

  // On its own, so that nothing but the bytes goes along to the other isolate
  static Future<_All> _away(Uint8List packed) => Isolate.run(() => _All.of(packed));
}

class _All {
  _All._(this._rows, this._names, this._words, this._having, this._servers);

  /// Throws for anything that isn't a whole list.
  factory _All.of(Uint8List packed) {
    // Half a file is unpacked without a word, so how much there has to be is in its first line
    final lines = utf8.decode(gzip.decode(packed)).split('\n');
    final [what, version, servers, rows] = lines.first.split('\t');
    final first = 1 + int.parse(servers), end = first + int.parse(rows);
    if (what != 'hospitals' ||
        version != '1' ||
        first < 2 ||
        end <= first ||
        lines.length != end + 1 ||
        lines.last != '') {
      throw const FormatException('Not a list of hospitals');
    }
    final addresses = [for (final line in lines.getRange(1, first)) Uri.parse(line)];
    if (addresses.any((it) => it.scheme != 'https' || it.host.isEmpty)) throw const FormatException('Not a server');

    final hospitals = <Hospital>[], names = <String>[], having = <String, List<int>>{};
    final short = <String, String>{}; // the same few towns and states again and again
    String once(String said) => short.putIfAbsent(said, () => said);
    for (final line in lines.getRange(first, end)) {
      final [name, city, state, server] = line.split('\t');
      final plain = _plain(name);
      for (final part in [plain, _plain(city), state.toLowerCase(), _states[state] ?? '']) {
        for (final word in part.split(' ')) {
          if (word.isNotEmpty) (having[word] ??= []).add(hospitals.length);
        }
      }
      hospitals.add((name: name, city: once(city), state: once(state), server: addresses[int.parse(server)]));
      names.add(plain);
    }
    final words = having.keys.toList()..sort();
    return _All._(hospitals, names, words, [for (final word in words) Uint32List.fromList(having[word]!)], addresses);
  }

  final List<Hospital> _rows;
  final List<String> _names; // of each row, in plain letters
  final List<String> _words; // all there are, in order
  final List<Uint32List> _having; // the rows that have each
  final List<Uri> _servers;

  ({List<Hospital> found, bool more}) find(String typed) {
    final words = typed.split(' ').where((word) => word.isNotEmpty).toSet();
    if (words.isEmpty) return (found: const [], more: false);
    final met = Uint32List(_rows.length); // how many of the words each row has, as long as it has them all
    var count = 0;
    for (final word in words) {
      var any = false;
      for (var i = _firstFrom(word); i < _words.length && _words[i].startsWith(word); i++) {
        for (final row in _having[i]) {
          if (met[row] == count) {
            met[row]++;
            any = true;
          }
        }
      }
      if (!any) return (found: const [], more: false);
      count++;
    }
    final begin = <int>[], others = <int>[];
    for (var row = 0; row < met.length && begin.length <= _most; row++) {
      if (met[row] != count) continue;
      if (_names[row].startsWith(typed)) {
        begin.add(row);
      } else if (others.length <= _most) {
        others.add(row);
      }
    }
    final all = begin.followedBy(others);
    return (found: [for (final row in all.take(_most)) _rows[row]], more: all.length > _most);
  }

  /// Where the words begin that aren't before [word].
  int _firstFrom(String word) {
    var low = 0, high = _words.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_words[middle].compareTo(word) < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  Uri? serverOf(Uri address) {
    if (address.scheme != 'https' || address.userInfo.isNotEmpty || address.port != 443) return null;
    // [Uri] has taken out every "..", but for one that only the server would see
    if (_hidden.hasMatch(address.path)) return null;
    Uri? best;
    for (final server in _servers) {
      if (server.host == address.host &&
          (address.path == server.path || address.path.startsWith('${server.path}/')) &&
          server.path.length >= (best?.path.length ?? 0)) {
        best = server;
      }
    }
    return best;
  }
}

/// What stands for "/", "\", ".", "%" or nothing at all in a path.
final _hidden = RegExp(r'%(?:2f|5c|2e|25|00)|\\', caseSensitive: false);

/// In small letters without accents, with one space for whatever is between two words: "St. Mary’s" is "st marys".
String _plain(String text) {
  final made = StringBuffer();
  var gap = false;
  for (final code in text.toLowerCase().codeUnits) {
    if (_apostrophes.contains(code) ||
        code >= 0x300 && code < 0x370 ||
        code >= 0x200b && code < 0x2010 ||
        code >= 0x202a && code < 0x202f) {
      continue; // an accent of its own, or what isn't seen
    }
    final isLetter = code < 0x80
        ? code >= 0x61 && code <= 0x7a || code >= 0x30 && code <= 0x39
        : code >= 0xc0 && code != 0xd7 && code != 0xf7 && (code < 0x2000 || code >= 0x3040);
    if (!isLetter) {
      gap = true;
      continue;
    }
    if (gap && made.isNotEmpty) made.write(' ');
    gap = false;
    final plain = code < 0x80 ? null : _accents[code];
    plain == null ? made.writeCharCode(code) : made.write(plain);
  }
  return made.toString();
}

final _apostrophes = "'’‘ʼ`´".codeUnits.toSet();

final _accents = {
  for (final MapEntry(key: plain, value: letters) in const {
    'a': 'àáâãäåāăą',
    'ae': 'æ',
    'c': 'çćĉċč',
    'd': 'ďđð',
    'e': 'èéêëēĕėęě',
    'g': 'ĝğġģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįı',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņňŉ',
    'o': 'òóôõöøōŏő',
    'oe': 'œ',
    'r': 'ŕŗř',
    's': 'śŝşš',
    'ss': 'ß',
    't': 'ţťŧ',
    'th': 'þ',
    'u': 'ùúûüũūŭůűų',
    'w': 'ŵ',
    'y': 'ýÿŷ',
    'z': 'źżž',
  }.entries)
    for (final letter in letters.codeUnits) letter: plain,
};

const _states = {
  'AK': 'alaska',
  'AL': 'alabama',
  'AR': 'arkansas',
  'AS': 'american samoa',
  'AZ': 'arizona',
  'CA': 'california',
  'CO': 'colorado',
  'CT': 'connecticut',
  'DC': 'district of columbia',
  'DE': 'delaware',
  'FL': 'florida',
  'GA': 'georgia',
  'GU': 'guam',
  'HI': 'hawaii',
  'IA': 'iowa',
  'ID': 'idaho',
  'IL': 'illinois',
  'IN': 'indiana',
  'KS': 'kansas',
  'KY': 'kentucky',
  'LA': 'louisiana',
  'MA': 'massachusetts',
  'MD': 'maryland',
  'ME': 'maine',
  'MI': 'michigan',
  'MN': 'minnesota',
  'MO': 'missouri',
  'MP': 'northern mariana islands',
  'MS': 'mississippi',
  'MT': 'montana',
  'NC': 'north carolina',
  'ND': 'north dakota',
  'NE': 'nebraska',
  'NH': 'new hampshire',
  'NJ': 'new jersey',
  'NM': 'new mexico',
  'NV': 'nevada',
  'NY': 'new york',
  'OH': 'ohio',
  'OK': 'oklahoma',
  'OR': 'oregon',
  'PA': 'pennsylvania',
  'PR': 'puerto rico',
  'RI': 'rhode island',
  'SC': 'south carolina',
  'SD': 'south dakota',
  'TN': 'tennessee',
  'TX': 'texas',
  'UT': 'utah',
  'VA': 'virginia',
  'VI': 'virgin islands',
  'VT': 'vermont',
  'WA': 'washington',
  'WI': 'wisconsin',
  'WV': 'west virginia',
  'WY': 'wyoming',
};
