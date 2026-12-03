import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';

part 'cache.g.dart';

@collection
class CacheEntry {
  Id id = Isar.autoIncrement;
  @Index(unique: true, replace: true)
  late String key;
  late String cipher;
}

class DeviceCache {
  DeviceCache(this._database, this._key);
  final Isar _database;
  final SecretKey _key;
  final _aes = AesGcm.with256bits();

  static Future<DeviceCache> open(String encodedKey) async {
    final directory = await getApplicationSupportDirectory();
    final digest = await Sha256().hash(base64Decode(encodedKey));
    final name = 'crm_${base64UrlEncode(digest.bytes).replaceAll('=', '')}';
    final db =
        Isar.getInstance(name) ??
        await Isar.open(
          [CacheEntrySchema],
          name: name,
          directory: directory.path,
        );
    return DeviceCache(db, SecretKey(base64Decode(encodedKey)));
  }

  static Future<String> newKey() async => base64Encode(
    await (await AesGcm.with256bits().newSecretKey()).extractBytes(),
  );

  Future<dynamic> read(String key) async {
    final entry = await _database.cacheEntrys.getByKey(key);
    if (entry == null) return null;
    final box = SecretBox.fromConcatenation(
      base64Decode(entry.cipher),
      nonceLength: 12,
      macLength: 16,
    );
    return jsonDecode(utf8.decode(await _aes.decrypt(box, secretKey: _key)));
  }

  Future<void> put(String key, Object? data) async {
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(data)),
      secretKey: _key,
    );
    final row = CacheEntry()
      ..key = key
      ..cipher = base64Encode(box.concatenation());
    await _database.writeTxn(() => _database.cacheEntrys.putByKey(row));
  }

  Future<void> clear() =>
      _database.writeTxn(() => _database.cacheEntrys.clear());
}
