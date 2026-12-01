import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PinLockService {
  const PinLockService({this._storage = const FlutterSecureStorage()});

  static const _keyPrefix = 'abonosakto_pin_';

  final FlutterSecureStorage _storage;

  String _keyFor(String userId) => '$_keyPrefix$userId';

  Future<String?> readPin(String userId) => _storage.read(key: _keyFor(userId));

  Future<bool> hasPin(String userId) async => await readPin(userId) != null;

  Future<void> savePin(String userId, String pin) =>
      _storage.write(key: _keyFor(userId), value: pin);

  Future<void> clearPin(String userId) => _storage.delete(key: _keyFor(userId));
}
