import 'web_storage_stub.dart' if (dart.library.js_interop) 'web_storage_web.dart' as platform;

/// Camada de persistência Web de alta capacidade (IndexedDB com fallback seguro).
class WebStorage {
  static Future<String?> read(String key) => platform.readWebStorage(key);
  static Future<bool> write(String key, String value) => platform.writeWebStorage(key, value);
  static Future<void> delete(String key) => platform.deleteWebStorage(key);
}
