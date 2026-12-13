import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/services/app_update_service.dart';
import 'package:mobile_iii_3d/widgets/app_update_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService.resetForTest();
  });

  tearDown(() {
    AppUpdateService.resetForTest();
  });

  test('extractVersionSignature lê serviceWorkerVersion e usa fallback SHA-256', () {
    const sample1 = '_flutter.loader.load({ serviceWorkerSettings: { serviceWorkerVersion: "2730791959" } });';
    const sample2 = '_flutter.loader.load({ serviceWorkerSettings: { serviceWorkerVersion: "9988776655" } });';
    expect(AppUpdateService.extractVersionSignature(sample1), 'sw:2730791959');
    expect(AppUpdateService.extractVersionSignature(sample2), 'sw:9988776655');

    final shaA = AppUpdateService.extractVersionSignature('bootstrap sem serviceWorkerVersion A');
    final shaB = AppUpdateService.extractVersionSignature('bootstrap sem serviceWorkerVersion B');
    expect(shaA, startsWith('sha:'));
    expect(shaB, startsWith('sha:'));
    expect(shaA, isNot(equals(shaB)));
  });

  test('detecta nova publicação, respeita dispensa e reavisa em versão ainda mais nova', () async {
    String currentServerBootstrap = 'serviceWorkerVersion: "1001"';
    AppUpdateService.testBootstrapFetcher = () async => currentServerBootstrap;

    await AppUpdateService.init(checkInterval: const Duration(hours: 1));
    expect(AppUpdateService.loadedVersion, 'sw:1001');
    expect(AppUpdateService.updateAvailable.value, isFalse);

    // Mesma versão -> sem aviso
    expect(await AppUpdateService.checkForUpdate(), isFalse);
    expect(AppUpdateService.updateAvailable.value, isFalse);

    // Nova publicação no Firebase -> ativa aviso
    currentServerBootstrap = 'serviceWorkerVersion: "1002"';
    expect(await AppUpdateService.checkForUpdate(), isTrue);
    expect(AppUpdateService.updateAvailable.value, isTrue);
    expect(AppUpdateService.bannerDismissed.value, isFalse);

    // Usuário dispensa para terminar cadastro
    AppUpdateService.dismissBanner();
    expect(AppUpdateService.bannerDismissed.value, isTrue);

    // Mesma versão 1002 continua dispensada
    expect(await AppUpdateService.checkForUpdate(), isTrue);
    expect(AppUpdateService.bannerDismissed.value, isTrue);

    // Publicação ainda mais nova (1003) volta a mostrar o banner
    currentServerBootstrap = 'serviceWorkerVersion: "1003"';
    expect(await AppUpdateService.checkForUpdate(), isTrue);
    expect(AppUpdateService.bannerDismissed.value, isFalse);
  });

  testWidgets('AppUpdateBannerHost exibe banner ao detectar atualização e executa recarregamento', (tester) async {
    String currentServerBootstrap = 'serviceWorkerVersion: "5001"';
    bool reloaded = false;
    AppUpdateService.testBootstrapFetcher = () async => currentServerBootstrap;
    AppUpdateService.testReloader = () async {
      reloaded = true;
    };

    await tester.runAsync(() => AppUpdateService.init(checkInterval: const Duration(hours: 1)));

    await tester.pumpWidget(
      const MaterialApp(
        home: AppUpdateBannerHost(
          child: Scaffold(body: Center(child: Text('Conteúdo Principal'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('banner_app_update_available')), findsNothing);
    expect(find.text('Conteúdo Principal'), findsOneWidget);

    // Simula nova publicação no servidor
    currentServerBootstrap = 'serviceWorkerVersion: "5002"';
    await tester.runAsync(() => AppUpdateService.checkForUpdate());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('banner_app_update_available')), findsOneWidget);
    expect(find.text('O aplicativo foi atualizado!'), findsOneWidget);

    // Toca em Atualizar agora
    await tester.tap(find.byKey(const Key('btn_atualizar_app_agora')));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(reloaded, isTrue);

    // Toca em dispensar (X)
    await tester.tap(find.byKey(const Key('btn_dispensar_banner_update')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('banner_app_update_available')), findsNothing);
  });
}
