import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const String _idbName = 'bru_jeff_3d_erp_idb';
const int _idbVersion = 1;
const String _storeName = 'kv';

Future<web.IDBDatabase?>? _dbFuture;

Future<web.IDBDatabase?> _openDb() {
  if (_dbFuture != null) return _dbFuture!;
  final completer = Completer<web.IDBDatabase?>();
  try {
    final request = web.window.indexedDB.open(_idbName, _idbVersion);
    request.onupgradeneeded = ((web.Event _) {
      try {
        final db = request.result as web.IDBDatabase?;
        if (db != null && !db.objectStoreNames.contains(_storeName)) {
          db.createObjectStore(_storeName);
        }
      } catch (_) {}
    }).toJS;
    request.onsuccess = ((web.Event _) {
      if (!completer.isCompleted) {
        completer.complete(request.result as web.IDBDatabase?);
      }
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
    request.onblocked = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  _dbFuture = completer.future;
  return _dbFuture!;
}

/// Lê um registro JSON persistido no IndexedDB do navegador (capacidade de centenas de MB).
Future<String?> readWebStorage(String key) async {
  try {
    final db = await _openDb();
    if (db == null) return null;
    final completer = Completer<String?>();
    final tx = db.transaction(_storeName.toJS, 'readonly');
    final store = tx.objectStore(_storeName);
    final req = store.get(key.toJS);
    req.onsuccess = ((web.Event _) {
      if (!completer.isCompleted) {
        final res = req.result;
        if (res != null && res.isA<JSString>()) {
          completer.complete((res as JSString).toDart);
        } else {
          completer.complete(null);
        }
      }
    }).toJS;
    req.onerror = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
    return await completer.future;
  } catch (_) {
    return null;
  }
}

/// Grava um registro JSON no IndexedDB do navegador (supera o limite de 5 MB do localStorage).
Future<bool> writeWebStorage(String key, String value) async {
  try {
    final db = await _openDb();
    if (db == null) return false;
    final completer = Completer<bool>();
    final tx = db.transaction(_storeName.toJS, 'readwrite');
    final store = tx.objectStore(_storeName);
    store.put(value.toJS, key.toJS);
    tx.oncomplete = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(true);
    }).toJS;
    tx.onerror = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
    tx.onabort = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
    return await completer.future;
  } catch (_) {
    return false;
  }
}

Future<void> deleteWebStorage(String key) async {
  try {
    final db = await _openDb();
    if (db == null) return;
    final completer = Completer<void>();
    final tx = db.transaction(_storeName.toJS, 'readwrite');
    tx.objectStore(_storeName).delete(key.toJS);
    tx.oncomplete = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    tx.onerror = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    await completer.future;
  } catch (_) {}
}
