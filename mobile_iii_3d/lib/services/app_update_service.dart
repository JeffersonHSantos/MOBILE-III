import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'app_update_web_stub.dart' if (dart.library.js_interop) 'app_update_web.dart' as platform;
import 'cloud_sync_service.dart';

/// Detecta automaticamente quando uma nova versão do aplicativo foi publicada no Firebase Hosting
/// e exibe o aviso para recarregar o app com segurança (sem perder dados pendentes).
class AppUpdateService {
  static final ValueNotifier<bool> updateAvailable = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> bannerDismissed = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> isReloading = ValueNotifier<bool>(false);

  static String? _loadedVersion;
  static String? _lastNotifiedVersion;
  static Timer? _timer;
  static DateTime? _lastCheckAt;
  static bool _initialized = false;

  /// Overrides opcionais para testes automatizados.
  @visibleForTesting
  static Future<String?> Function()? testBootstrapFetcher;

  @visibleForTesting
  static Future<void> Function()? testReloader;

  static String? get loadedVersion => _loadedVersion;

  /// Extrai a assinatura única da versão publicada a partir do `flutter_bootstrap.js`.
  static String? extractVersionSignature(String? bootstrapText) {
    if (bootstrapText == null) return null;
    final trimmed = bootstrapText.trim();
    if (trimmed.isEmpty) return null;

    final swMatch = RegExp(
      r'''serviceWorkerVersion\s*:\s*["']([^"']+)["']''',
    ).firstMatch(trimmed);
    if (swMatch != null) {
      final v = (swMatch.group(1) ?? '').trim();
      if (v.isNotEmpty) return 'sw:$v';
    }

    // Fallback à prova de futuro: hash SHA-256 do conteúdo de flutter_bootstrap.js
    final digest = sha256.convert(utf8.encode(trimmed)).toString();
    return 'sha:${digest.substring(0, 16)}';
  }

  static Future<String?> _fetchCurrentSignature() async {
    final fetcher = testBootstrapFetcher ?? platform.platformFetchBootstrapText;
    final text = await fetcher();
    return extractVersionSignature(text);
  }

  /// Inicializa o monitoramento automático de novas publicações (somente Web em produção).
  static Future<void> init({
    Duration checkInterval = const Duration(minutes: 2),
  }) async {
    if (_initialized) return;
    if (!kIsWeb && testBootstrapFetcher == null) return;
    _initialized = true;

    _loadedVersion = await _fetchCurrentSignature();
    _lastCheckAt = DateTime.now();

    _timer?.cancel();
    _timer = Timer.periodic(checkInterval, (_) {
      checkForUpdate();
    });

    if (kIsWeb) {
      platform.platformRegisterVisibilityListener(() {
        checkForUpdate(minGap: const Duration(seconds: 20));
      });
    }
  }

  /// Verifica se já existe uma nova versão publicada no servidor.
  static Future<bool> checkForUpdate({Duration minGap = Duration.zero}) async {
    if (!kIsWeb && testBootstrapFetcher == null) return false;
    final now = DateTime.now();
    if (minGap > Duration.zero &&
        _lastCheckAt != null &&
        now.difference(_lastCheckAt!) < minGap) {
      return updateAvailable.value;
    }
    _lastCheckAt = now;

    final remote = await _fetchCurrentSignature();
    if (remote == null || remote.isEmpty) return false;

    if (_loadedVersion == null) {
      // Se o app abriu offline, apenas registra a primeira assinatura vista ao reconectar.
      _loadedVersion = remote;
      return false;
    }

    if (remote != _loadedVersion) {
      final isNewerThanDismissed = _lastNotifiedVersion != remote;
      _lastNotifiedVersion = remote;
      if (isNewerThanDismissed) {
        bannerDismissed.value = false;
      }
      updateAvailable.value = true;
      return true;
    }

    return false;
  }

  /// Oculta temporariamente o aviso até a próxima publicação ou recarregamento.
  static void dismissBanner() {
    bannerDismissed.value = true;
  }

  /// Sincroniza eventuais alterações pendentes na nuvem e recarrega o app limpo.
  static Future<void> applyUpdateNow() async {
    if (isReloading.value) return;
    isReloading.value = true;
    try {
      await CloudSyncService.flushOfflineQueue().timeout(
        const Duration(seconds: 3),
        onTimeout: () => 0,
      );
    } catch (_) {}

    try {
      final reloader = testReloader ?? platform.platformClearCachesAndReload;
      await reloader();
    } finally {
      isReloading.value = false;
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _timer?.cancel();
    _timer = null;
    _initialized = false;
    _loadedVersion = null;
    _lastNotifiedVersion = null;
    _lastCheckAt = null;
    updateAvailable.value = false;
    bannerDismissed.value = false;
    isReloading.value = false;
    testBootstrapFetcher = null;
    testReloader = null;
  }
}
