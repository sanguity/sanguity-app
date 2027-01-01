/// The hospitals a person can look for, by name or town, and their servers. The list comes with the app, so nobody is asked and
/// nobody hears what's typed. scripts/make_hospitals.py makes it, and says at its top what the file is like.
///
/// It has each organisation at each of its servers, as Epic's list names them, with its sites. A person knows the site, the
/// organisation or the town, so all of them are looked through, and one organisation at one server is one result.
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

/// An organisation at one of its servers. [site] is the one of its sites that was found, with its [city] and [state], in its
/// short form. Where the organisation itself was, that's null. Both can be empty.
typedef Hospital = ({String name, String? site, String city, String state, Uri server});

/// Everything here throws [NoHospitals] where the list can't be read, and tries anew when asked again.
class Hospitals {
  Hospitals([AssetBundle? from]) : _from = from ?? rootBundle;

  final AssetBundle _from;
  Future<_All>? _all;
  Future<List<Uri>>? _servers;

  /// Those where each word of [typed] begins a word of the organisation's name, or of the name, the city or the state of one of
  /// its sites, the same for all words. First by how many of the words, in a row, begin the organisation's name, then by how
  /// many of its sites were found, so that a town has its big hospitals first, then by name.
  ///
  /// Of some organisations the list has no place at all, so a town typed can't be found there. For those it's enough that the
  /// first words typed begin their name, and they come after all others. 50 at most of both, and whether there are more.
  Future<({List<Hospital> found, bool more})> find(String typed) async {
    final all = _all ??= _away(_All.of);
    return (await _orNone(all, () => identical(_all, all) ? _all = null : null)).find(typed);
  }

  /// The server of the list that [address] is at or below, or null. Only what has one may be sent anything. It reads no more
  /// than the servers.
  Future<Uri?> serverOf(Uri address) async {
    final servers = _servers ??= _away(_serversIn);
    return _serverOf(address, await _orNone(servers, () => identical(_servers, servers) ? _servers = null : null));
  }

  Future<bool> isKnown(Uri address) async => await serverOf(address) != null;

  /// Whether a server of the list is on the machine that [address] is on, whatever its path.
  Future<bool> isOnList(Uri address) async {
    final servers = _servers ??= _away(_serversIn);
    final all = await _orNone(servers, () => identical(_servers, servers) ? _servers = null : null);
    return all.any((server) => isUnder(address, server.replace(path: '')));
  }

  static Future<T> _orNone<T>(Future<T> read, void Function() forget) async {
    try {
      return await read;
    } catch (_) {
      forget();
      throw const NoHospitals();
    }
  }

  Future<T> _away<T>(T Function(Uint8List) read) async => _run(read, Uint8List.sublistView(await _from.load(_file)));

  // On its own, so that nothing but the bytes goes along to the other isolate
  static Future<T> _run<T>(T Function(Uint8List) read, Uint8List packed) => Isolate.run(() => read(packed));
}

/// How many lines the list has of each, by its first line.
({int servers, int organisations, int places}) _head(String line) {
  final [what, version, servers, organisations, places] = line.split('\t');
  final counts = (servers: int.parse(servers), organisations: int.parse(organisations), places: int.parse(places));
  if (what != 'hospitals' || version != '2' || counts.servers < 1 || counts.organisations < 1) {
    throw const FormatException('Not a list of hospitals');
  }
  return counts;
}

Uri _server(String line) {
  final server = Uri.parse(line);
  if (server.scheme != 'https' || server.host.isEmpty || line.contains('@') || server.port != 443) {
    throw const FormatException('Not a server');
  }
  return server;
}

/// Only the servers. All of it is unpacked, which finds damage, but nothing else is kept.
List<Uri> _serversIn(Uint8List packed) {
  final start = _Start();
  gzip.decoder.startChunkedConversion(start)
    ..add(packed)
    ..close();
  return start.servers;
}

class _Start implements Sink<List<int>> {
  final _kept = BytesBuilder();
  var _lines = 0, _last = 0, _most = 1;
  var _all = 0; // the lines there have to be

  @override
  void add(List<int> data) {
    for (final byte in data) {
      if (_lines < _most) _kept.addByte(byte);
      _last = byte;
      if (byte != 0x0a || ++_lines != 1) continue;
      final (:servers, :organisations, :places) = _head(utf8.decode(_kept.toBytes()).trimRight());
      _most = 1 + servers;
      _all = _most + organisations + places;
    }
  }

  @override
  void close() {
    // Half a file is unpacked without a word
    if (_lines == 0 || _lines != _all || _last != 0x0a) throw const FormatException('Not a whole list');
  }

  List<Uri> get servers => [
    for (final line in utf8.decode(_kept.takeBytes()).trimRight().split('\n').skip(1)) _server(line),
  ];
}

/// Whether [address] is at or below [server], over https and as the machine there reads it too.
bool isUnder(Uri address, Uri server) => _serverOf(address, [server]) != null;

Uri? _serverOf(Uri address, List<Uri> servers) {
  if (address.scheme != 'https' || address.userInfo.isNotEmpty || address.port != 443) return null;
  // [Uri] has taken out every "..", but for one that only the server would see
  if (_hidden.hasMatch(address.path)) return null;
  Uri? best;
  for (final server in servers) {
    if (server.host == address.host &&
        (address.path == server.path || address.path.startsWith('${server.path}/')) &&
        server.path.length >= (best?.path.length ?? 0)) {
      best = server;
    }
  }
  return best;
}

typedef _Town = ({String city, String state, List<String> words});

/// The organisations, and the places of each one after the other. The first ones of each are its own, without a site's name.
class _All {
  /// Throws for anything that isn't a whole list.
  factory _All.of(Uint8List packed) {
    final lines = utf8.decode(gzip.decode(packed)).split('\n');
    final (servers: many, :organisations, :places) = _head(lines.first);
    if (lines.length != 2 + many + organisations + places || lines.last != '') {
      throw const FormatException('Not a whole list');
    }
    final addresses = [for (final line in lines.getRange(1, 1 + many)) _server(line)];
    final names = <String>[], words = <List<String>>[], servers = <Uri>[], starts = <int>[0];
    final sites = <String>[], towns = <_Town>[], townOf = <int>[];
    final having = <String, List<int>>{}, known = <String, int>{};
    for (var at = 1 + many; at < lines.length - 1;) {
      final [name, server, count] = lines[at++].split('\t');
      final its = _wordsOf(name), end = at + int.parse(count);
      if (end <= at || end >= lines.length) throw const FormatException('Not its places');
      for (; at < end; at++) {
        final [site, city, state] = lines[at].split('\t');
        final town = known['$city\t$state'] ??= () {
          towns.add((
            city: city,
            state: state,
            words: [..._wordsOf(city), ..._wordsOf(state), ..._wordsOf(_states[state] ?? '')],
          ));
          return towns.length - 1;
        }();
        for (final word in _wordsOf(site).followedBy(towns[town].words)) {
          if (its.contains(word)) continue; // found by the organisation's
          (having[word] ??= []).add(sites.length);
          if (_same[word] case final same?) (having[same] ??= []).add(sites.length);
        }
        sites.add(site);
        townOf.add(town);
      }
      names.add(name);
      words.add(its);
      servers.add(addresses[int.parse(server)]);
      starts.add(sites.length);
    }
    if (names.length != organisations) throw const FormatException('Not all organisations');
    final often = <String, int>{};
    for (final its in words) {
      often.update(its.join(' '), (count) => count + 1, ifAbsent: () => 1);
    }
    final all = having.keys.toList()..sort();
    return _All._(
      names,
      words,
      [for (final its in words) often[its.join(' ')]! > 1],
      servers,
      Uint32List.fromList(starts),
      sites,
      towns,
      Uint32List.fromList(townOf),
      all,
      [for (final word in all) Uint32List.fromList(having[word]!)],
    );
  }

  _All._(
    this._names,
    this._nameWords,
    this._isShared,
    this._servers,
    this._starts,
    this._sites,
    this._towns,
    this._townOf,
    this._words,
    this._having,
  );

  // Of each organisation
  final List<String> _names;
  final List<List<String>> _nameWords;
  final List<bool> _isShared; // its name, with another
  final List<Uri> _servers;
  final Uint32List _starts; // its first place, and at the end how many there are

  // Of each place
  final List<String> _sites;
  final List<_Town> _towns;
  final Uint32List _townOf;

  final List<String> _words; // all that places have, in order, but for those of their organisation's name
  final List<Uint32List> _having; // the places that have each

  ({List<Hospital> found, bool more}) find(String typed) {
    final said = _wordsOf(typed), telling = _telling(said);
    final asked = telling.isEmpty ? said : telling, words = asked.toSet();
    if (words.isEmpty) return (found: const [], more: false);
    // How many of the words each place has with its organisation's name, as long as it has them all; and the name by itself
    final met = Uint32List(_sites.length), named = Uint32List(_names.length);
    var count = 0, any = true;
    for (final word in words) {
      any = false;
      void meets(int place) {
        if (met[place] != count) return;
        met[place]++;
        any = true;
      }

      for (var i = _firstFrom(word); i < _words.length && _words[i].startsWith(word); i++) {
        _having[i].forEach(meets);
      }
      for (var one = 0; one < _names.length; one++) {
        if (!_nameWords[one].any((its) => _begins(word, its))) continue;
        if (named[one] == count) named[one]++;
        for (var place = _starts[one]; place < _starts[one + 1]; place++) {
          meets(place);
        }
      }
      if (!any) break;
      count++;
    }

    final found = <({int one, int row, int sites, bool isWhole})>[];
    for (var one = 0; one < _names.length; one++) {
      var own = 0, sites = 0;
      for (var place = _starts[one]; place < _starts[one + 1]; place++) {
        if (any && met[place] == count) _sites[place].isEmpty ? own++ : sites++;
      }
      var row = _inARow(asked, _telling(_nameWords[one]));
      // "St" alone says nothing of "St. Louis"
      if (asked.length > 1 && asked.take(row).every(_same.containsKey)) row = 0;
      final isWhole = own + sites > 0;
      if (isWhole || row > 0 && _isNowhere(one)) found.add((one: one, row: row, sites: sites, isWhole: isWhole));
    }
    found.sort((a, b) {
      if (a.isWhole != b.isWhole) return a.isWhole ? -1 : 1;
      if (a.row != b.row) return b.row - a.row;
      return a.sites != b.sites ? b.sites - a.sites : a.one - b.one;
    });
    return (
      found: [for (final it in found.take(_most)) _shown(it.one, asked, words, (place) => met[place] == count)],
      more: found.length > _most,
    );
  }

  /// Whether the list has no site, no town and no state of it.
  bool _isNowhere(int one) {
    final place = _starts[one], town = _towns[_townOf[place]];
    return _starts[one + 1] == place + 1 && _sites[place].isEmpty && town.city.isEmpty && town.state.isEmpty;
  }

  /// With a site only if that says more than the name: where the name and its own states aren't what was found, or another has
  /// the same name. Of several the one whose town, and the start of its name, say most of what was typed, then the one in the
  /// town, then the one called most like the organisation, then the shortest.
  Hospital _shown(int one, List<String> asked, Set<String> words, bool Function(int place) isMet) {
    final own = <int>[];
    int? best;
    var bestScore = (0, 0, 0, 0);
    final like = _telling(_nameWords[one]);
    final inTown = <int, Set<String>>{}; // which of the words each town has
    for (var place = _starts[one]; place < _starts[one + 1]; place++) {
      if (!isMet(place)) continue;
      final site = _sites[place];
      if (site.isEmpty) {
        own.add(place);
        if (!_isShared[one]) continue;
      }
      if (own.isNotEmpty && !_isShared[one]) break; // its own come first
      if (site.isEmpty) continue;
      final town = inTown[_townOf[place]] ??= {
        for (final word in words)
          if (_towns[_townOf[place]].words.any((its) => _begins(word, its))) word,
      };
      final its = _telling(_wordsOf(site));
      final said = {...town, ...asked.take(_inARow(asked, its))}.length;
      final score = (said, town.length, _inARow(like, its), -site.length);
      if (best == null || _isMore(score, bestScore)) (best, bestScore) = (place, score);
    }
    final place = best ?? (own.length == 1 ? own.single : null); // one of several states would be a guess
    final town = place == null ? null : _towns[_townOf[place]];
    return (
      name: _names[one],
      site: best == null ? null : _sites[best],
      city: town?.city ?? '',
      state: town?.state ?? '',
      server: _servers[one],
    );
  }

  static bool _isMore((int, int, int, int) a, (int, int, int, int) b) {
    if (a.$1 != b.$1) return a.$1 > b.$1;
    if (a.$2 != b.$2) return a.$2 > b.$2;
    return a.$3 != b.$3 ? a.$3 > b.$3 : a.$4 > b.$4;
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
}

/// Two ways to write one word.
const _same = {'st': 'saint', 'saint': 'st', 'mt': 'mount', 'mount': 'mt', 'ft': 'fort', 'fort': 'ft'};

bool _begins(String typed, String word) => word.startsWith(typed) || (_same[word]?.startsWith(typed) ?? false);

/// How many of the words typed, from the first on, begin those of a name, from its first on.
int _inARow(List<String> typed, List<String> name) {
  var count = 0;
  while (count < typed.length && count < name.length && _begins(typed[count], name[count])) {
    count++;
  }
  return count;
}

/// Without the words that some write and others leave out.
List<String> _telling(List<String> words) => [
  for (final word in words)
    if (!const {'and', 'of', 'the'}.contains(word)) word,
];

List<String> _wordsOf(String text) => [
  for (final word in _plain(text).split(' '))
    if (word.isNotEmpty) word,
];

/// What stands for "/", "\", ".", "%" or nothing at all in a path, or does for a server that reads more into it than it should
/// (%c0%ae as ".", "..;" as "..").
final _hidden = RegExp(r'%(?:2f|5c|2e|25|00|c0|c1|e0%80|f0%80)|\\|/\.\.', caseSensitive: false);

/// In small letters without accents, with one space for whatever is between two words: "St. Mary’s" is "st marys". "&" is "and".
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
      if (code == 0x26) made.write(made.isEmpty ? 'and' : ' and');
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
