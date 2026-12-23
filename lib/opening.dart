/// How the records are opened, for now: with the key the phone keeps, or a first one. No lock yet, and no way to bring a
/// backup back.
library;

import 'engine/engine.dart';
import 'phone/phone.dart';

/// Opens the records with the phone's key. A new key is made only where the phone says it has none and there are no
/// records, and it's kept before anything is written with it. Throws [EngineFailed] or [EngineRefused].
Future<void> openRecords(Engine engine, Phone phone) async {
  final loaded = await engine.loaded;
  if (loaded.open) return;
  final keys = switch (await phone.readKeys()) {
    KeyThere(:final keys) => keys,
    KeyUnreadable() => throw EngineFailed(failedSaid),
    KeyNone() when loaded.records => throw EngineFailed(noKeySaid),
    KeyNone() => await _firstKey(phone),
  };
  await engine.open(keys);
}

Future<List<String>> _firstKey(Phone phone) async {
  final keys = [newKey()];
  try {
    await phone.keepKeys(keys);
  } on PhoneFailed catch (e) {
    throw EngineFailed(e.said);
  }
  return keys;
}
