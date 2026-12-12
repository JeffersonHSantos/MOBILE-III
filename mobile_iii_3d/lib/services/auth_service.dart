import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../database/db_helper.dart';

class AuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static String? lastError;
  static AuthCredential? _pendingLinkCredential;
  static String? _pendingLinkEmail;
  static String? _pendingLinkProviderName;
  static bool _isLinkingPendingCredential = false;

  static String? get pendingLinkEmail => _pendingLinkEmail;
  static String? get pendingLinkProviderName => _pendingLinkProviderName;
  static bool get hasPendingLink => _pendingLinkCredential != null;

  static User? get currentFirebaseUser => isFirebaseReady ? _auth.currentUser : null;

  static void clearPendingLink() {
    _pendingLinkCredential = null;
    _pendingLinkEmail = null;
    _pendingLinkProviderName = null;
  }

  static String _friendlyFirebaseAuthMessage(
    FirebaseAuthException e,
    String contextLabel,
  ) {
    final code = e.code.replaceFirst('auth/', '');
    switch (code) {
      case 'email-already-in-use':
        return 'Este e-mail já está cadastrado. Tente entrar ou use "Esqueci a senha".';
      case 'invalid-email':
        return 'Informe um endereço de e-mail válido.';
      case 'weak-password':
        return 'A senha é muito fraca. Use pelo menos 6 caracteres.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou senha incorretos. Verifique os dados e tente novamente.';
      case 'user-disabled':
        return 'Esta conta foi desativada.';
      case 'too-many-requests':
        return 'Muitas tentativas seguidas. Aguarde alguns instantes e tente novamente.';
      case 'operation-not-allowed':
        return 'O login por E-mail/Senha precisa estar ativado no Firebase Authentication.';
      case 'network-request-failed':
        return 'Sem conexão com a internet. Verifique sua rede e tente novamente.';
      case 'popup-closed-by-user':
        return 'Login com $contextLabel cancelado pelo usuário.';
      default:
        return '${e.code}: ${e.message ?? 'Erro de autenticação ($contextLabel)'}';
    }
  }

  static void _handleFirebaseAuthException(
    FirebaseAuthException e,
    String providerName,
  ) {
    if (e.code == 'account-exists-with-different-credential' ||
        e.code == 'auth/account-exists-with-different-credential') {
      _pendingLinkCredential = e.credential;
      _pendingLinkEmail = e.email;
      _pendingLinkProviderName = providerName;

      final emailText = (e.email != null && e.email!.isNotEmpty)
          ? ' (${e.email})'
          : '';
      lastError =
          'Já existe uma conta com este e-mail$emailText usando outro método (ex: Google ou E-mail/Senha). Entre com seu método original agora para vincular o $providerName automaticamente.';
      return;
    }

    lastError = _friendlyFirebaseAuthMessage(e, providerName);
  }

  static Future<void> _linkPendingCredentialIfNeeded(User user) async {
    final pending = _pendingLinkCredential;
    if (pending == null || _isLinkingPendingCredential) return;

    if (_pendingLinkEmail != null &&
        user.email != null &&
        _pendingLinkEmail!.toLowerCase() != user.email!.toLowerCase()) {
      return;
    }

    _isLinkingPendingCredential = true;
    try {
      await user.linkWithCredential(pending);
      debugPrint(
        'Provedor $_pendingLinkProviderName vinculado com sucesso à conta ${user.email}.',
      );
      clearPendingLink();
    } on FirebaseAuthException catch (e) {
      debugPrint(
        'Aviso ao vincular credencial pendente [${e.code}]: ${e.message}',
      );
      if (e.code == 'provider-already-linked' ||
          e.code == 'credential-already-in-use') {
        clearPendingLink();
      }
    } catch (e) {
      debugPrint('Erro ao vincular credencial pendente: $e');
    } finally {
      _isLinkingPendingCredential = false;
    }
  }

  static String _providerNameFromId(String? providerId) {
    switch (providerId) {
      case 'github.com':
        return 'github';
      case 'apple.com':
        return 'apple';
      case 'google.com':
        return 'google';
      case 'password':
        return 'email';
      default:
        return 'firebase';
    }
  }

  static Stream<Map<String, dynamic>?> get authenticatedUserChanges async* {
    if (!isFirebaseReady) {
      yield null;
      return;
    }

    await for (final user in _auth.authStateChanges()) {
      if (user == null) {
        yield null;
        continue;
      }

      final providerId = user.providerData.isNotEmpty
          ? user.providerData.first.providerId
          : 'password';
      final provider = _providerNameFromId(providerId);

      try {
        yield await _toUserMap(user, provider);
      } catch (e) {
        debugPrint('Erro ao mapear usuário em authenticatedUserChanges: $e');
      }
    }
  }

  static bool get isFirebaseReady {
    try {
      final app = Firebase.app();
      final apiKey = app.options.apiKey;
      final projectId = app.options.projectId;
      return apiKey.isNotEmpty && projectId.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> signOut() async {
    lastError = null;
    clearPendingLink();
    try {
      if (isFirebaseReady) {
        await _auth.signOut();
      }
      if (!kIsWeb) {
        try {
          await GoogleSignIn.instance.signOut();
        } catch (_) {}
      }
    } catch (e) {
      lastError = e.toString();
      debugPrint('Erro ao encerrar sessão: $e');
    }
  }

  /// Cria uma nova conta (Firebase Auth quando disponível, com fallback local offline/testes).
  static Future<Map<String, dynamic>?> registerWithEmailPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    lastError = null;
    final cleanName = name.trim();
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedPassword = password.trim();

    if (cleanName.isEmpty) {
      lastError = 'Informe seu nome ou o nome do estúdio.';
      return null;
    }
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      lastError = 'Informe um endereço de e-mail válido.';
      return null;
    }
    if (normalizedPassword.length < 6) {
      lastError = 'A senha deve ter pelo menos 6 caracteres.';
      return null;
    }

    if (isFirebaseReady) {
      try {
        final credential = await _auth.createUserWithEmailAndPassword(
          email: normalizedEmail,
          password: normalizedPassword,
        );
        final user = credential.user;
        if (user == null) {
          lastError = 'Não foi possível concluir o cadastro no Firebase.';
          return null;
        }

        try {
          await user.updateDisplayName(cleanName);
          await user.reload();
        } catch (_) {}

        await _linkPendingCredentialIfNeeded(user);

        final refreshed = _auth.currentUser ?? user;
        if (!refreshed.emailVerified) {
          try {
            await refreshed.sendEmailVerification();
          } catch (e) {
            debugPrint('Aviso ao enviar e-mail de confirmação: $e');
          }
        }
        try {
          await DbHelper.upsertSocialUser(
            email: normalizedEmail,
            name: cleanName,
            provider: 'email',
            firebaseUid: refreshed.uid,
          );
        } catch (_) {}

        return {
          'id': refreshed.uid,
          'email': refreshed.email ?? normalizedEmail,
          'nome': cleanName,
          'provider': 'email',
          'emailVerified': refreshed.emailVerified,
        };
      } on FirebaseAuthException catch (e) {
        lastError = _friendlyFirebaseAuthMessage(e, 'Cadastro');
        debugPrint('Erro FirebaseAuth no cadastro [${e.code}]: ${e.message}');
        return null;
      } catch (e) {
        lastError = 'Erro ao criar conta: $e';
        debugPrint('Erro inesperado no cadastro: $e');
        return null;
      }
    }

    // Fallback offline / ambiente de testes sem Firebase inicializado
    try {
      final newId = await DbHelper.registerUser(
        email: normalizedEmail,
        password: normalizedPassword,
        name: cleanName,
        provider: 'local',
      );
      return {
        'id': newId,
        'email': normalizedEmail,
        'nome': cleanName,
        'provider': 'local',
        'emailVerified': true,
      };
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('já cadastrado')) {
        lastError = 'Este e-mail já está cadastrado. Tente entrar com sua senha.';
      } else {
        lastError = 'Erro ao criar conta local: $msg';
      }
      return null;
    }
  }

  /// Reenvia o e-mail oficial de confirmação do Firebase Auth para o usuário atual.
  static Future<bool> sendVerificationEmail() async {
    lastError = null;
    if (!isFirebaseReady) {
      lastError = 'Firebase não está inicializado.';
      return false;
    }
    final user = _auth.currentUser;
    if (user == null) {
      lastError = 'Nenhuma sessão ativa para enviar a confirmação.';
      return false;
    }
    try {
      await user.sendEmailVerification();
      return true;
    } on FirebaseAuthException catch (e) {
      lastError = _friendlyFirebaseAuthMessage(e, 'Confirmação de e-mail');
      return false;
    } catch (e) {
      lastError = 'Não foi possível reenviar o e-mail de confirmação: $e';
      return false;
    }
  }

  /// Recarrega o usuário atual no Firebase e informa se o e-mail já foi verificado.
  static Future<bool> checkEmailVerified() async {
    lastError = null;
    if (!isFirebaseReady) return true;
    final user = _auth.currentUser;
    if (user == null) return false;
    try {
      await user.reload();
      final refreshed = _auth.currentUser;
      final verified = refreshed?.emailVerified ?? false;
      if (verified && refreshed != null) {
        // Força renovação do JWT para que as Firestore Rules enxerguem imediatamente `email_verified == true`.
        try {
          await refreshed.getIdToken(true);
        } catch (_) {}
      }
      return verified;
    } catch (e) {
      lastError = 'Não foi possível verificar o status do e-mail: $e';
      return false;
    }
  }

  /// Dispara e-mail oficial de redefinição de senha via Firebase Auth.
  static Future<bool> sendPasswordResetEmail(String email) async {
    lastError = null;
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      lastError = 'Informe um e-mail válido para recuperar a senha.';
      return false;
    }
    if (!isFirebaseReady) {
      lastError = 'Recuperação de senha por e-mail requer conexão ativa com o Firebase.';
      return false;
    }

    try {
      await _auth.sendPasswordResetEmail(email: normalizedEmail);
      return true;
    } on FirebaseAuthException catch (e) {
      lastError = _friendlyFirebaseAuthMessage(e, 'Recuperação de senha');
      return false;
    } catch (e) {
      lastError = 'Não foi possível enviar o e-mail de recuperação: $e';
      return false;
    }
  }

  static const bool _enableDemoEnv =
      bool.fromEnvironment('ENABLE_DEMO_LOGIN', defaultValue: false);

  /// Conta demo desligada por padrão em produção; só é ativada explicitamente
  /// com `--dart-define=ENABLE_DEMO_LOGIN=true` ou em testes unitários.
  @visibleForTesting
  static bool allowDemoLoginForTests = false;

  static bool get isDemoLoginAllowed => _enableDemoEnv || allowDemoLoginForTests;

  static Future<Map<String, dynamic>?> signInWithEmailPassword(
    String email,
    String password,
  ) async {
    lastError = null;
    final normalizedEmail = email.trim();
    final normalizedPassword = password.trim();

    if (normalizedEmail.isEmpty || normalizedPassword.isEmpty) {
      lastError = 'Informe e-mail e senha para entrar.';
      return null;
    }

    if (isFirebaseReady) {
      try {
        final credential = await _auth.signInWithEmailAndPassword(
          email: normalizedEmail,
          password: normalizedPassword,
        );

        final user = credential.user;
        if (user != null) {
          await _linkPendingCredentialIfNeeded(user);
          return {
            'id': user.uid,
            'email': user.email ?? normalizedEmail,
            'nome': (user.displayName != null && user.displayName!.trim().isNotEmpty)
                ? user.displayName!.trim()
                : normalizedEmail.split('@').first,
            'provider': 'email',
            'emailVerified': user.emailVerified,
          };
        }
      } on FirebaseAuthException catch (e) {
        lastError = _friendlyFirebaseAuthMessage(e, 'E-mail/Senha');
        debugPrint('Tentativa Firebase Email/Senha falhou: ${e.code} - ${e.message}');
      } catch (e) {
        lastError = 'Não foi possível autenticar agora: $e';
      }

      if (isDemoLoginAllowed &&
          normalizedEmail.toLowerCase() == 'admin@teste.com' &&
          normalizedPassword == '123456') {
        lastError = null;
        return {
          'id': 1,
          'email': 'admin@teste.com',
          'nome': 'Administrador',
          'provider': 'local',
        };
      }

      lastError ??= 'E-mail ou senha inválidos. Tente novamente.';
      return null;
    }

    // Ambiente sem Firebase inicializado (offline / testes unitários)
    if (isDemoLoginAllowed &&
        normalizedEmail.toLowerCase() == 'admin@teste.com' &&
        normalizedPassword == '123456') {
      lastError = null;
      return {
        'id': 1,
        'email': 'admin@teste.com',
        'nome': 'Administrador',
        'provider': 'local',
      };
    }

    final localUser = await DbHelper.login(normalizedEmail, normalizedPassword);
    if (localUser != null) {
      lastError = null;
      return localUser;
    }

    lastError ??= 'E-mail ou senha inválidos. Tente novamente.';
    return null;
  }

  static Future<Map<String, dynamic>?> signInWithGoogle() async {
    lastError = null;
    try {
      if (!isFirebaseReady) {
        lastError = 'Firebase não está inicializado.';
        return null;
      }

      if (kIsWeb) {
        final provider = GoogleAuthProvider()
          ..addScope('email')
          ..addScope('profile');

        try {
          final userCredential = await _auth.signInWithPopup(provider);
          final user = userCredential.user;
          if (user != null) {
            return await _toUserMap(user, 'google');
          }
        } on FirebaseAuthException catch (e) {
          debugPrint('Google Popup [${e.code}]: ${e.message}');
          if (e.code == 'popup-blocked' ||
              e.code == 'auth/popup-blocked' ||
              e.code == 'cancelled-popup-request' ||
              e.code == 'auth/cancelled-popup-request') {
            debugPrint('Popup bloqueado pelo navegador, redirecionando...');
            await _auth.signInWithRedirect(provider);
            return {'status': 'redirecting'};
          }
          _handleFirebaseAuthException(e, 'Google');
          return null;
        } catch (e) {
          debugPrint('Popup falhou ($e). Iniciando signInWithRedirect...');
          await _auth.signInWithRedirect(provider);
          return {'status': 'redirecting'};
        }
        return null;
      }

      await GoogleSignIn.instance.initialize();
      final googleUser = await GoogleSignIn.instance.authenticate();

      final googleAuth = googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      final firebaseUser = await _auth.signInWithCredential(credential);
      return await _toUserMap(firebaseUser.user, 'google');
    } on FirebaseAuthException catch (error) {
      _handleFirebaseAuthException(error, 'Google');
      debugPrint('FirebaseAuthException no Google Sign-In: $lastError');
      return null;
    } catch (error) {
      lastError = error.toString();
      debugPrint('Erro no Google Sign-In: $lastError');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> signInWithApple() async {
    lastError = null;
    try {
      if (!isFirebaseReady) {
        lastError = 'Firebase não está inicializado.';
        return null;
      }

      final provider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');

      if (kIsWeb) {
        try {
          final userCredential = await _auth.signInWithPopup(provider);
          final user = userCredential.user;
          if (user != null) {
            return await _toUserMap(user, 'apple');
          }
        } on FirebaseAuthException catch (e) {
          debugPrint('Apple Popup [${e.code}]: ${e.message}');
          if (e.code == 'popup-blocked' ||
              e.code == 'auth/popup-blocked' ||
              e.code == 'cancelled-popup-request' ||
              e.code == 'auth/cancelled-popup-request') {
            await _auth.signInWithRedirect(provider);
            return {'status': 'redirecting'};
          }
          _handleFirebaseAuthException(e, 'Apple');
          return null;
        } catch (e) {
          debugPrint('Apple Popup erro ($e). Iniciando redirect...');
          await _auth.signInWithRedirect(provider);
          return {'status': 'redirecting'};
        }
        return null;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS) {
        final credential = await SignInWithApple.getAppleIDCredential(
          scopes: [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
        );

        final oauthCredential = OAuthProvider('apple.com').credential(
          idToken: credential.identityToken,
          accessToken: credential.authorizationCode,
        );

        final userCredential = await _auth.signInWithCredential(oauthCredential);
        return await _toUserMap(userCredential.user, 'apple');
      }

      final userCredential = await _auth.signInWithProvider(provider);
      return await _toUserMap(userCredential.user, 'apple');
    } on FirebaseAuthException catch (error) {
      _handleFirebaseAuthException(error, 'Apple');
      debugPrint('FirebaseAuthException no Apple Sign-In: $lastError');
      return null;
    } catch (error) {
      lastError = error.toString();
      debugPrint('Erro no Apple Sign-In: $lastError');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> signInWithGitHub() async {
    lastError = null;
    try {
      if (!isFirebaseReady) {
        lastError = 'Firebase não está inicializado.';
        return null;
      }

      final provider = GithubAuthProvider()
        ..addScope('read:user')
        ..addScope('user:email');

      if (kIsWeb) {
        try {
          final userCredential = await _auth.signInWithPopup(provider);
          final user = userCredential.user;
          if (user != null) {
            return await _toUserMap(user, 'github');
          }
        } on FirebaseAuthException catch (e) {
          debugPrint('GitHub Popup [${e.code}]: ${e.message}');
          if (e.code == 'popup-blocked' ||
              e.code == 'auth/popup-blocked' ||
              e.code == 'cancelled-popup-request' ||
              e.code == 'auth/cancelled-popup-request') {
            await _auth.signInWithRedirect(provider);
            return {'status': 'redirecting'};
          }
          _handleFirebaseAuthException(e, 'GitHub');
          return null;
        } catch (e) {
          debugPrint('GitHub Popup erro ($e). Iniciando redirect...');
          await _auth.signInWithRedirect(provider);
          return {'status': 'redirecting'};
        }
        return null;
      }

      final userCredential = await _auth.signInWithProvider(provider);
      return await _toUserMap(userCredential.user, 'github');
    } on FirebaseAuthException catch (error) {
      _handleFirebaseAuthException(error, 'GitHub');
      debugPrint('FirebaseAuthException no GitHub Sign-In: $lastError');
      return null;
    } catch (error) {
      lastError = error.toString();
      debugPrint('Erro no GitHub Sign-In: $lastError');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> getWebRedirectResult() async {
    if (!kIsWeb || !isFirebaseReady) {
      return null;
    }

    try {
      final credential = await _auth.getRedirectResult();
      final user = credential.user;
      if (user != null) {
        final providerId = credential.additionalUserInfo?.providerId;
        final provider = _providerNameFromId(providerId);

        return await _toUserMap(user, provider);
      }

      final currentUser = _auth.currentUser;
      if (currentUser != null) {
        final providerId = currentUser.providerData.isNotEmpty
            ? currentUser.providerData.first.providerId
            : 'password';
        final provider = _providerNameFromId(providerId);

        return await _toUserMap(currentUser, provider);
      }

      return null;
    } on FirebaseAuthException catch (error) {
      _handleFirebaseAuthException(error, 'provedor social');
      debugPrint('FirebaseAuthException no getWebRedirectResult: $lastError');
      return null;
    } catch (error) {
      lastError = error.toString();
      debugPrint('Erro no getWebRedirectResult: $lastError');
      return null;
    }
  }

  static Future<Map<String, dynamic>> _toUserMap(
    User? user,
    String provider,
  ) async {
    if (user == null) {
      throw Exception('O provedor não retornou um usuário válido.');
    }

    await _linkPendingCredentialIfNeeded(user);

    final email = user.email;
    final name = user.displayName;

    if (email != null && email.isNotEmpty) {
      try {
        await DbHelper.upsertSocialUser(
          email: email,
          name: name?.trim().isNotEmpty == true
              ? name!
              : 'Usuário ${provider[0].toUpperCase()}${provider.substring(1)}',
          provider: provider,
          firebaseUid: user.uid,
        );
      } catch (dbError) {
        debugPrint('Aviso: Falha ao sincronizar usuário social no banco local: $dbError');
      }
    }

    return {
      'id': user.uid,
      'email': email ?? '$provider-user@unknown.com',
      'nome': name != null && name.trim().isNotEmpty
          ? name
          : 'Usuário ${provider[0].toUpperCase()}${provider.substring(1)}',
      'provider': provider,
      'emailVerified': provider == 'email' ? user.emailVerified : true,
    };
  }
}
