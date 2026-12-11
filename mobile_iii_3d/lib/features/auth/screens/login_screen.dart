import 'dart:async';

import 'package:flutter/material.dart';

import '../../../services/auth_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/social_brand_icons.dart';
import '../../home/screens/home_screen.dart';
import 'email_verification_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _isLoading = false;
  bool _navigatingToHome = false;
  StreamSubscription<Map<String, dynamic>?>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _restoreWebRedirectLogin();
    _authSubscription = AuthService.authenticatedUserChanges.listen((user) {
      if (!mounted || user == null) return;
      _goToHome(user);
    });
  }

  Future<void> _restoreWebRedirectLogin() async {
    final user = await AuthService.getWebRedirectResult();
    if (!mounted) return;
    if (user == null) {
      if (AuthService.hasPendingLink && AuthService.pendingLinkEmail != null) {
        _emailController.text = AuthService.pendingLinkEmail!;
        setState(() {});
      }
      if (AuthService.lastError != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final isPendingLink = AuthService.hasPendingLink;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isPendingLink
                    ? AuthService.lastError!
                    : 'Erro no login social: ${AuthService.lastError}',
              ),
              backgroundColor: isPendingLink
                  ? const Color(0xFFD97706)
                  : const Color(0xFFDC2626),
              duration: Duration(seconds: isPendingLink ? 7 : 4),
            ),
          );
        });
      }
      return;
    }
    _goToHome(user);
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _goToHome(Map<String, dynamic> user) async {
    if (_navigatingToHome || !mounted) return;
    _navigatingToHome = true;

    if (user['provider'] == 'email' && user['emailVerified'] == false) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => EmailVerificationScreen(user: user)),
      );
      return;
    }

    try {
      await CloudSyncService.attachUser(user);
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
    );
  }

  Future<void> _abrirDialogEsqueciSenha() async {
    final resetEmailCtrl = TextEditingController(text: _emailController.text.trim());
    bool sending = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.lock_reset_rounded, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(child: Text('Recuperar Senha')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Informe o e-mail da sua conta. Enviaremos um link oficial para você redefinir sua senha.',
                style: TextStyle(fontSize: 13, color: context.appTextSecondary),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('input_reset_email'),
                controller: resetEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'E-mail cadastrado',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              key: const Key('btn_enviar_reset_senha'),
              onPressed: sending
                  ? null
                  : () async {
                      setDlgState(() => sending = true);
                      final ok = await AuthService.sendPasswordResetEmail(resetEmailCtrl.text);
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (!mounted) return;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Link de recuperação enviado para ${resetEmailCtrl.text.trim()}! Verifique também o spam.'
                                : (AuthService.lastError ?? 'Não foi possível enviar o e-mail de recuperação.'),
                          ),
                          backgroundColor: ok ? AppColors.success : AppColors.warningDark,
                        ),
                      );
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: Text(sending ? 'Enviando...' : 'Enviar Link'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSocialLogin(
    Future<Map<String, dynamic>?> Function() login,
    String providerName,
  ) async {
    setState(() => _isLoading = true);

    try {
      final user = await login();
      if (!mounted) return;

      // Se o fluxo precisou de redirecionamento do navegador
      if (user != null && user['status'] == 'redirecting') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Redirecionando para autenticação com $providerName...'),
            backgroundColor: const Color(0xFF4F46E5),
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }

      if (user == null) {
        final isPendingLink = AuthService.hasPendingLink;
        if (isPendingLink && AuthService.pendingLinkEmail != null) {
          _emailController.text = AuthService.pendingLinkEmail!;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AuthService.lastError == null
                  ? 'Não foi possível entrar com $providerName. Verifique as configurações do provedor.'
                  : isPendingLink
                      ? AuthService.lastError!
                      : 'Erro $providerName: ${AuthService.lastError}',
            ),
            backgroundColor: isPendingLink
                ? const Color(0xFFD97706)
                : const Color(0xFFDC2626),
            duration: Duration(seconds: isPendingLink ? 7 : 4),
          ),
        );
        return;
      }

      _goToHome(user);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text;

      final user = await AuthService.signInWithEmailPassword(email, password);

      if (!mounted) {
        return;
      }

      if (user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AuthService.lastError ?? 'Credenciais inválidas. Tente novamente.'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      await _goToHome(user);
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao tentar entrar: $error'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isCompact = screenWidth < 400;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: theme.brightness == Brightness.dark
                ? const [
                    Color(0xFF090D16),
                    Color(0xFF0F172A),
                    Color(0xFF1E1B4B),
                  ]
                : const [
                    Color(0xFFEEF2FF),
                    Color(0xFFF8FAFC),
                    Color(0xFFE0E7FF),
                  ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 16 : 24,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: theme.dividerColor),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x140F172A),
                        blurRadius: 28,
                        offset: Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isCompact ? 20 : 28,
                      vertical: 28,
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x334F46E5),
                                    blurRadius: 16,
                                    offset: Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.view_in_ar_rounded,
                                size: 34,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Bem-vindo de volta',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '3D Calc & Management ERP • Entre para continuar',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                          const SizedBox(height: 24),
                          if (AuthService.hasPendingLink) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0x1AF59E0B),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0x66F59E0B),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(
                                      Icons.link_rounded,
                                      size: 20,
                                      color: Color(0xFFF59E0B),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Entre com sua conta original (ex: Google ou E-mail/Senha) para vincular o ${AuthService.pendingLinkProviderName ?? 'provedor'} automaticamente.',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurface,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () {
                                      setState(() {
                                        AuthService.clearPendingLink();
                                      });
                                    },
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          if (CloudSyncService.pendingInviteCode != null &&
                              CloudSyncService.pendingInviteCode!.isNotEmpty) ...[
                            Container(
                              key: const Key('banner_pending_invite'),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: context.appTint(AppColors.cyan, lightAlpha: 0.10, darkAlpha: 0.18),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: context.appTintBorder(AppColors.cyan),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(
                                      Icons.groups_rounded,
                                      size: 20,
                                      color: AppColors.cyan,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Convite de Estúdio detectado (${CloudSyncService.pendingInviteCode})! Entre ou cadastre-se para conectar automaticamente.',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurface,
                                        height: 1.35,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Informe o e-mail.';
                              }
                              if (!value.contains('@')) {
                                return 'E-mail inválido.';
                              }
                              return null;
                            },
                            decoration: InputDecoration(
                              labelText: 'E-mail',
                              hintText: 'seuemail@exemplo.com',
                              prefixIcon: const Icon(Icons.email_outlined),
                              filled: true,
                              fillColor: theme.inputDecorationTheme.fillColor ?? context.appSurfaceAlt,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: context.appBorder),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: context.appBorder),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: context.appPrimary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Informe a senha.';
                              }
                              if (value.length < 4) {
                                return 'A senha deve ter pelo menos 4 caracteres.';
                              }
                              return null;
                            },
                            decoration: InputDecoration(
                              labelText: 'Senha',
                              hintText: 'Digite sua senha',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                              filled: true,
                              fillColor: theme.inputDecorationTheme.fillColor ?? context.appSurfaceAlt,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: context.appBorder),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(color: context.appBorder),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: context.appPrimary,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              SizedBox(
                                width: 24,
                                height: 24,
                                child: Checkbox(
                                  value: _rememberMe,
                                  onChanged: (value) {
                                    setState(() {
                                      _rememberMe = value ?? false;
                                    });
                                  },
                                  activeColor: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Lembrar de mim',
                                  style: TextStyle(fontSize: 13, color: context.appTextSecondary),
                                ),
                              ),
                              TextButton(
                                key: const Key('btn_esqueci_senha'),
                                onPressed: _isLoading ? null : _abrirDialogEsqueciSenha,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Esqueci a senha',
                                  style: TextStyle(
                                    color: context.appPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 50,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _handleLogin,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: _isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Text(
                                      'Entrar',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(child: Divider(color: context.appBorder)),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Text(
                                  'ou continue com',
                                  style: TextStyle(
                                    color: context.appTextSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Expanded(child: Divider(color: context.appBorder)),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _SocialLoginButton(
                                  key: const Key('btn_social_google'),
                                  icon: const GoogleBrandIcon(size: 19),
                                  label: 'Google',
                                  onPressed: _isLoading
                                      ? null
                                      : () => _handleSocialLogin(
                                            AuthService.signInWithGoogle,
                                            'Google',
                                          ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _SocialLoginButton(
                                  key: const Key('btn_social_apple'),
                                  icon: AppleBrandIcon(
                                    size: 19,
                                    color: context.isDark ? Colors.white : const Color(0xFF111827),
                                  ),
                                  label: 'Apple',
                                  onPressed: _isLoading
                                      ? null
                                      : () => _handleSocialLogin(
                                            AuthService.signInWithApple,
                                            'Apple',
                                          ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _SocialLoginButton(
                                  key: const Key('btn_social_github'),
                                  icon: GitHubBrandIcon(
                                    size: 19,
                                    color: context.isDark ? Colors.white : const Color(0xFF181717),
                                  ),
                                  label: 'GitHub',
                                  onPressed: _isLoading
                                      ? null
                                      : () => _handleSocialLogin(
                                            AuthService.signInWithGitHub,
                                            'GitHub',
                                          ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Ainda não tem conta?',
                                style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                              ),
                              TextButton(
                                key: const Key('btn_ir_para_cadastro'),
                                onPressed: _isLoading
                                    ? null
                                    : () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => const RegisterScreen(),
                                          ),
                                        );
                                      },
                                child: Text(
                                  'Cadastre-se',
                                  style: TextStyle(
                                    color: context.appPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SocialLoginButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback? onPressed;

  const _SocialLoginButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        side: BorderSide(
          color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
          width: 1.2,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
