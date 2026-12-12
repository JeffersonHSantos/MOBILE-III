/// Stub não-web: plataformas nativas utilizam SQLite diretamente.
Future<String?> readWebStorage(String key) async => null;

Future<bool> writeWebStorage(String key, String value) async => false;

Future<void> deleteWebStorage(String key) async {}
