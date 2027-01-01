/// Contract for live SQLite encryption (SQLCipher) key provisioning (#9).
abstract interface class DatabaseKeyProvider {
  /// Returns the hex/base64 encryption key from secure device storage or env.
  Future<String?> readKey();

  /// Persists a newly generated encryption key securely.
  Future<void> saveKey(String key);
}

class DatabaseEncryptionConfig {
  const DatabaseEncryptionConfig({
    required this.enabled,
    required this.keyProvider,
  });

  final bool enabled;
  final DatabaseKeyProvider keyProvider;
}
