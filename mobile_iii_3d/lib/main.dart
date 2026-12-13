import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'database/db_helper.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/quotes/screens/public_quote_screen.dart';
import 'firebase_options.dart';
import 'services/app_update_service.dart';
import 'services/cloud_sync_service.dart';
import 'services/theme_service.dart';
import 'widgets/app_ui.dart';
import 'widgets/app_update_banner.dart';

/// Chave PÚBLICA (Site Key) do Google Cloud Fraud Defense (reCAPTCHA Enterprise)
/// usada pelo Firebase App Check na Web.
const String kWebRecaptchaSiteKey = String.fromEnvironment(
  'RECAPTCHA_ENTERPRISE_SITE_KEY',
  defaultValue: '6LdbHEYuAAAAAG5qMFq41ukdyHt5mxjZSgiOE4vG',
);

/// Inicializa o Firebase App Check sem interromper o boot em modo offline/desktop/testes.
Future<void> initFirebaseAppCheckSafe() async {
  try {
    if (kIsWeb) {
      if (kWebRecaptchaSiteKey.isEmpty) return;
      await FirebaseAppCheck.instance.activate(
        providerWeb: ReCaptchaEnterpriseProvider(kWebRecaptchaSiteKey),
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
      );
    }
  } catch (e) {
    debugPrint('Aviso ao ativar Firebase App Check: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await initFirebaseAppCheckSafe();
  await DbHelper.init();
  await ThemeService.init();
  AppUpdateService.init();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  final String? initialRouteOverride;

  const MyApp({super.key, this.initialRouteOverride});

  static String? _extractQuotePayloadFromUri(Uri uri) {
    final direct = uri.queryParameters['q'];
    if (direct != null && direct.isNotEmpty) return direct;
    if (uri.fragment.contains('?')) {
      final fragUri = Uri.tryParse(uri.fragment);
      final fromFrag = fragUri?.queryParameters['q'];
      if (fromFrag != null && fromFrag.isNotEmpty) return fromFrag;
    }
    return null;
  }

  static String? _extractQuoteIdFromUri(Uri uri) {
    final direct = uri.queryParameters['id'];
    if (direct != null && direct.trim().isNotEmpty) return direct.trim();
    if (uri.fragment.contains('?')) {
      final fragUri = Uri.tryParse(uri.fragment);
      final fromFrag = fragUri?.queryParameters['id'];
      if (fromFrag != null && fromFrag.trim().isNotEmpty) return fromFrag.trim();
    }
    return null;
  }

  static String? _extractInviteCodeFromUri(Uri uri) {
    final direct = uri.queryParameters['c'] ?? uri.queryParameters['convite'];
    if (direct != null && direct.trim().isNotEmpty) {
      return CloudSyncService.normalizeInviteCode(direct);
    }
    if (uri.fragment.contains('?')) {
      final fragUri = Uri.tryParse(uri.fragment);
      final fromFrag = fragUri?.queryParameters['c'] ?? fragUri?.queryParameters['convite'];
      if (fromFrag != null && fromFrag.trim().isNotEmpty) {
        return CloudSyncService.normalizeInviteCode(fromFrag);
      }
    }
    return null;
  }

  static Route<dynamic> generateRoute(RouteSettings settings) {
    final routeName = settings.name ?? '/';
    final routeUri = Uri.tryParse(routeName);
    if (routeUri != null) {
      final inviteCode = _extractInviteCodeFromUri(routeUri);
      if (inviteCode != null && inviteCode.isNotEmpty) {
        CloudSyncService.pendingInviteCode = inviteCode;
      }
    }
    if (kIsWeb) {
      final webInvite = _extractInviteCodeFromUri(Uri.base);
      if (webInvite != null && webInvite.isNotEmpty) {
        CloudSyncService.pendingInviteCode = webInvite;
      }
    }

    if (routeUri != null &&
        (routeUri.path.contains('/orcamento') ||
            routeUri.path.contains('/comprar') ||
            routeUri.path.contains('/produto') ||
            routeUri.queryParameters.containsKey('q') ||
            routeUri.queryParameters.containsKey('id'))) {
      return MaterialPageRoute(
        settings: settings,
        builder: (_) => PublicQuoteScreen(
          quoteId: _extractQuoteIdFromUri(routeUri),
          encodedPayload: _extractQuotePayloadFromUri(routeUri),
        ),
      );
    }

    if (kIsWeb &&
        (Uri.base.path.contains('/orcamento') ||
            Uri.base.path.contains('/comprar') ||
            Uri.base.path.contains('/produto') ||
            Uri.base.queryParameters.containsKey('q') ||
            Uri.base.queryParameters.containsKey('id') ||
            Uri.base.fragment.contains('/orcamento') ||
            Uri.base.fragment.contains('/comprar') ||
            Uri.base.fragment.contains('/produto'))) {
      return MaterialPageRoute(
        settings: settings,
        builder: (_) => PublicQuoteScreen(
          quoteId: _extractQuoteIdFromUri(Uri.base),
          encodedPayload: _extractQuotePayloadFromUri(Uri.base),
        ),
      );
    }

    return MaterialPageRoute(
      settings: settings,
      builder: (_) => const LoginScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeMode,
      builder: (context, mode, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Bru e Jeff 3D — ERP',
          themeMode: mode,
          theme: ThemeService.lightTheme,
          darkTheme: ThemeService.darkTheme,
          builder: (context, child) => AppScaffoldMessenger(
            child: AppUpdateBannerHost(
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          initialRoute: initialRouteOverride,
          onGenerateRoute: generateRoute,
        );
      },
    );
  }
}
