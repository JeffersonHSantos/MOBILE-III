import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Busca `flutter_bootstrap.js` diretamente do servidor sem cache para detectar novas publicações.
Future<String?> platformFetchBootstrapText() async {
  try {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final response = await web.window
        .fetch(
          '/flutter_bootstrap.js?_v=$ts'.toJS,
          web.RequestInit(cache: 'no-store'),
        )
        .toDart;
    if (!response.ok) return null;
    final text = (await response.text().toDart).toDart;
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

/// Remove caches antigos do Flutter (se existirem) e recarrega a página para aplicar a nova versão.
Future<void> platformClearCachesAndReload() async {
  try {
    final cacheKeys = (await web.window.caches.keys().toDart).toDart;
    for (final keyJs in cacheKeys) {
      final key = keyJs.toDart;
      if (key.toLowerCase().contains('flutter')) {
        await web.window.caches.delete(key).toDart;
      }
    }
  } catch (_) {}

  try {
    final regs = (await web.window.navigator.serviceWorker.getRegistrations().toDart).toDart;
    for (final reg in regs) {
      await reg.unregister().toDart;
    }
  } catch (_) {}

  try {
    web.window.location.reload();
  } catch (_) {}
}

/// Registra listeners para checar atualizações assim que o usuário volta para o app/aba.
void platformRegisterVisibilityListener(void Function() onVisible) {
  try {
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'visible') {
          onVisible();
        }
      }).toJS,
    );
    web.window.addEventListener(
      'focus',
      ((web.Event _) {
        onVisible();
      }).toJS,
    );
  } catch (_) {}
}
