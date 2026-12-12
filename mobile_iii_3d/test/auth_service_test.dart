import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/services/auth_service.dart';
import 'package:mobile_iii_3d/utils/password_hasher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('conta demo fixa admin@teste.com fica bloqueada por padrão em produção', () async {
    AuthService.allowDemoLoginForTests = false;
    final blocked = await AuthService.signInWithEmailPassword(
      'admin@teste.com',
      '123456',
    );
    expect(blocked, isNull);
  });

  test('cadastro local salva senha com hash salgado e autentica sem vazar hash', () async {
    final email = 'seguranca_${DateTime.now().microsecondsSinceEpoch}@studio3d.com';
    await DbHelper.registerUser(
      email: email,
      password: 'MinhaSenhaForte!2026',
      name: 'Operador Seguro',
    );

    final ok = await AuthService.signInWithEmailPassword(email, 'MinhaSenhaForte!2026');
    expect(ok, isNotNull);
    expect(ok!['email'], email);
    expect(ok['provider'], 'local');
    expect(ok.containsKey('senha'), isFalse);

    final wrong = await AuthService.signInWithEmailPassword(email, 'senha_errada');
    expect(wrong, isNull);

    // Confirma que PasswordHasher usa salt único e não aceita texto puro
    final h1 = PasswordHasher.hash('segredo');
    final h2 = PasswordHasher.hash('segredo');
    expect(h1, isNot(equals(h2)));
    expect(PasswordHasher.verify('segredo', h1), isTrue);
    expect(PasswordHasher.verify('segredo', 'segredo'), isFalse);
  });

  test('upsertSocialUser salva perfil sem armazenar firebaseUid como senha local', () async {
    const socialEmail = 'social_tester@studio3d.com';
    await DbHelper.upsertSocialUser(
      email: socialEmail,
      name: 'Social Tester',
      provider: 'google',
      firebaseUid: 'uid_firebase_privado',
    );

    // Nunca pode autenticar via login local usando firebaseUid
    final blockedLogin = await DbHelper.login(socialEmail, 'uid_firebase_privado');
    expect(blockedLogin, isNull);

    // Consulta segura retorna os dados do perfil sem expor coluna senha
    final profile = await DbHelper.getUserByEmail(socialEmail);
    expect(profile, isNotNull);
    expect(profile!['nome'], 'Social Tester');
    expect(profile['provider'], 'google');
    expect(profile.containsKey('senha'), isFalse);
  });

  test('signOut executes without exceptions', () async {
    expect(() async => await AuthService.signOut(), returnsNormally);
  });
}
