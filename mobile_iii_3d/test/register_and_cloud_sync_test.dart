import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/auth/screens/email_verification_screen.dart';
import 'package:mobile_iii_3d/features/auth/screens/login_screen.dart';
import 'package:mobile_iii_3d/features/auth/screens/register_screen.dart';
import 'package:mobile_iii_3d/features/backup/screens/backup_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
import 'package:mobile_iii_3d/features/team/screens/team_workspace_screen.dart';
import 'package:mobile_iii_3d/main.dart';
import 'package:mobile_iii_3d/services/auth_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    CloudSyncService.pendingInviteCode = null;
    await CloudSyncService.detachUser();
  });

  testWidgets('LoginScreen abre RegisterScreen, valida senhas, cria conta e entra na HomeScreen', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);
    final uniqueEmail = 'studio_${DateTime.now().millisecondsSinceEpoch}@teste3d.com';

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const LoginScreen(),
    ));
    await tester.pumpAndSettle();

    // 1. Abrir diálogo Esqueci a senha
    final btnReset = find.byKey(const Key('btn_esqueci_senha'));
    await tester.ensureVisible(btnReset);
    await tester.tap(btnReset);
    await tester.pumpAndSettle();
    expect(find.text('Recuperar Senha'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    // 2. Ir para Cadastre-se
    final btnCadastro = find.byKey(const Key('btn_ir_para_cadastro'));
    await tester.ensureVisible(btnCadastro);
    await tester.tap(btnCadastro);
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.text('Criar sua conta'), findsOneWidget);

    // 3. Validar erro quando senhas não conferem
    await tester.enterText(find.byKey(const Key('input_register_name')), 'Estúdio Alpha 3D');
    await tester.enterText(find.byKey(const Key('input_register_email')), uniqueEmail);
    await tester.enterText(find.byKey(const Key('input_register_password')), 'SenhaForte123');
    await tester.enterText(find.byKey(const Key('input_register_confirm')), 'OutraSenha999');

    final btnCriar = find.byKey(const Key('btn_confirmar_cadastro'));
    await tester.ensureVisible(btnCriar);
    await tester.tap(btnCriar);
    await tester.pumpAndSettle();
    expect(find.text('As senhas não conferem.'), findsOneWidget);

    // 4. Corrigir confirmação e concluir cadastro
    await tester.enterText(find.byKey(const Key('input_register_confirm')), 'SenhaForte123');
    await tester.ensureVisible(btnCriar);
    await tester.tap(btnCriar);
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('Olá, Estúdio Alpha 3D').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('Olá, Estúdio Alpha 3D'), findsOneWidget);
    expect(find.text(uniqueEmail), findsOneWidget);

    // 5. E-mail duplicado deve ser recusado com mensagem clara
    final duplicado = await tester.runAsync(
      () => AuthService.registerWithEmailPassword(
        name: 'Outro Nome',
        email: uniqueEmail,
        password: 'SenhaForte123',
      ),
    );
    expect(duplicado, isNull);
    expect(AuthService.lastError, contains('já está cadastrado'));

    // 6. Login com a conta recém-criada funciona normalmente
    final logado = await tester.runAsync(
      () => AuthService.signInWithEmailPassword(uniqueEmail, 'SenhaForte123'),
    );
    expect(logado, isNotNull);
    expect(logado?['nome'], 'Estúdio Alpha 3D');
  });

  test('Isolamento de dados por conta: Usuário A e Usuário B possuem bancos e empresa totalmente separados', () async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final userA = {
      'id': 'uid_a_$stamp',
      'email': 'a_$stamp@teste.com',
      'nome': 'Maker A',
      'provider': 'local',
    };
    final userB = {
      'id': 'uid_b_$stamp',
      'email': 'b_$stamp@teste.com',
      'nome': 'Maker B',
      'provider': 'local',
    };

    // Usuário A grava dados exclusivos
    await CloudSyncService.attachUser(userA);
    await DbHelper.insert('filamentos', {
      'id': 'fil_only_a',
      'marca': 'Marca A',
      'material': 'PLA',
      'corNome': 'Azul Exclusivo A',
      'pesoInicialGramas': 1000.0,
      'pesoAtualGramas': 900.0,
      'precoPago': 110.0,
    });
    await CompanySettingsService.save(empresaNome: 'Empresa A 3D');

    // Troca para Usuário B: NÃO pode ver dados do Usuário A
    await CloudSyncService.attachUser(userB);
    final filsBInicio = await DbHelper.getAll('filamentos');
    expect(filsBInicio.any((f) => f['id'] == 'fil_only_a'), isFalse);
    final compBInicio = await CompanySettingsService.load();
    expect(compBInicio.empresaNome, isNot('Empresa A 3D'));

    await DbHelper.insert('filamentos', {
      'id': 'fil_only_b',
      'marca': 'Marca B',
      'material': 'PETG',
      'corNome': 'Verde Exclusivo B',
      'pesoInicialGramas': 1000.0,
      'pesoAtualGramas': 750.0,
      'precoPago': 135.0,
    });
    await CompanySettingsService.save(empresaNome: 'Empresa B 3D');

    // Volta para Usuário A: preserva seus dados e não mistura os do B
    await CloudSyncService.attachUser(userA);
    final filsAFim = await DbHelper.getAll('filamentos');
    expect(filsAFim.any((f) => f['id'] == 'fil_only_a'), isTrue);
    expect(filsAFim.any((f) => f['id'] == 'fil_only_b'), isFalse);
    final compAFim = await CompanySettingsService.load();
    expect(compAFim.empresaNome, 'Empresa A 3D');
  });

  test('Convites e permissões do Estúdio Compartilhado (código, normalização, WhatsApp e papéis)', () {
    final code = CloudSyncService.generateReadableInviteCode(Random(42));
    expect(code, matches(RegExp(r'^3D-[A-Z2-9]{6}$')));

    expect(CloudSyncService.normalizeInviteCode('  k9m4p2 '), '3D-K9M4P2');
    expect(CloudSyncService.normalizeInviteCode('3d-k9m4p2'), '3D-K9M4P2');
    expect(CloudSyncService.normalizeInviteCode('   '), '');

    final link = CloudSyncService.buildInviteLink('k9m4p2');
    expect(link, 'https://mobile-iii-3d.web.app/convite?c=3D-K9M4P2');

    final invite = WorkspaceInvite(
      code: '3D-K9M4P2',
      workspaceId: 'ws_owner1',
      workspaceName: 'Estúdio Família 3D',
      role: 'editor',
      expiresAt: DateTime(2026, 12, 12, 18, 0),
    );
    final waMsg = CloudSyncService.buildWhatsAppInviteMessage(invite);
    expect(waMsg, contains('Estúdio Família 3D'));
    expect(waMsg, contains('3D-K9M4P2'));
    expect(waMsg, contains('Editor'));
    expect(waMsg, contains(link));

    const ws = WorkspaceInfo(
      id: 'ws_owner1',
      name: 'Estúdio Família 3D',
      ownerUid: 'uid_owner',
      memberUids: ['uid_owner', 'uid_editor', 'uid_viewer'],
      members: [
        WorkspaceMember(uid: 'uid_owner', nome: 'Jefferson', email: 'jeff@3d.com', role: 'owner'),
        WorkspaceMember(uid: 'uid_editor', nome: 'Esposa', email: 'esposa@3d.com', role: 'editor'),
        WorkspaceMember(uid: 'uid_viewer', nome: 'Contador', email: 'cont@3d.com', role: 'viewer'),
      ],
    );
    expect(ws.isOwner('uid_owner'), isTrue);
    expect(ws.isOwner('uid_editor'), isFalse);
    expect(ws.canEdit('uid_owner'), isTrue);
    expect(ws.canEdit('uid_editor'), isTrue);
    expect(ws.canEdit('uid_viewer'), isFalse);
    expect(ws.roleFor('uid_viewer'), 'viewer');
    expect(ws.members[0].roleLabel, 'Dono');
    expect(ws.members[1].roleLabel, 'Editor');
    expect(ws.members[2].roleLabel, 'Visualizador');
  });

  testWidgets('EmailVerificationScreen exibe e-mail e ações oficiais de confirmação sem overflow', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const EmailVerificationScreen(
        user: {
          'id': 'uid_test_1',
          'nome': 'Maker Teste',
          'email': 'maker@estudio3d.com',
          'provider': 'email',
          'emailVerified': false,
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Confirme seu e-mail'), findsOneWidget);
    expect(find.text('maker@estudio3d.com'), findsOneWidget);
    expect(find.byKey(const Key('btn_ja_confirmei_email')), findsOneWidget);
    expect(find.byKey(const Key('btn_reenviar_verificacao')), findsOneWidget);
    expect(find.text('Voltar ao Login / Usar outra conta'), findsOneWidget);
  });

  testWidgets('BackupScreen exibe painel de Nuvem Firebase por Conta sem overflow', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const BackupScreen(),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('card_cloud_sync_status')), findsOneWidget);
    expect(find.text('Nuvem Firebase por Conta (Firestore)'), findsOneWidget);
  });

  testWidgets('SettingsScreen abre Equipe & Estúdio Compartilhado no Modo Escuro sem overflow', (tester) async {
    await tester.runAsync(() async {
      await CloudSyncService.attachUser({
        'id': 'uid_team_ui',
        'nome': 'Jefferson',
        'email': 'jeff@teste.com',
        'provider': 'local',
      });
      await DbHelper.database;
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const SettingsScreen(),
    ));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pumpAndSettle();

    final btnEquipe = find.byKey(const Key('btn_config_equipe'));
    expect(btnEquipe, findsOneWidget);
    await tester.tap(btnEquipe);
    await tester.pumpAndSettle();

    expect(find.byType(TeamWorkspaceScreen), findsOneWidget);
    expect(find.byKey(const Key('card_studio_ativo')), findsOneWidget);
    expect(find.byKey(const Key('btn_gerar_convite')), findsOneWidget);
    expect(find.byKey(const Key('input_codigo_convite')), findsOneWidget);
    expect(find.byKey(const Key('btn_aceitar_convite')), findsOneWidget);
    expect(find.text('Estúdio Local (Jefferson)'), findsOneWidget);
  });

  testWidgets('Rota /convite?c=k9m4p2 captura código pendente e exibe aviso na LoginScreen', (tester) async {
    await tester.pumpWidget(const MyApp(initialRouteOverride: '/convite?c=k9m4p2'));
    await tester.pumpAndSettle();

    expect(CloudSyncService.pendingInviteCode, '3D-K9M4P2');
    expect(find.byKey(const Key('banner_pending_invite')), findsOneWidget);
    expect(find.textContaining('3D-K9M4P2'), findsOneWidget);
  });
}
