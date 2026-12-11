import 'dart:async';
import 'package:flutter/material.dart';
import '../../../services/auth_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../widgets/app_ui.dart';
import '../../home/screens/home_screen.dart';
import 'login_screen.dart';

class EmailVerificationScreen extends StatefulWidget {
  final Map<String, dynamic> user;

  const EmailVerificationScreen({super.key, required this.user});

  @override
  State<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _isChecking = false;
  bool _isResending = false;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds--);
      }
    });
  }

  Future<void> _verificarAgora() async {
    setState(() => _isChecking = true);
    try {
      final verified = await AuthService.checkEmailVerified();
      if (!mounted) return;

      if (!verified) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ainda não detectamos a confirmação. Abra o link enviado ao seu e-mail (confira também o Spam) e toque novamente.',
            ),
            backgroundColor: AppColors.warningDark,
          ),
        );
        return;
      }

      final updatedUser = Map<String, dynamic>.from(widget.user)
        ..['emailVerified'] = true;

      await CloudSyncService.attachUser(updatedUser);
      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => HomeScreen(user: updatedUser)),
        (_) => false,
      );
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<void> _reenviarEmail() async {
    if (_cooldownSeconds > 0) return;
    setState(() => _isResending = true);
    try {
      final ok = await AuthService.sendVerificationEmail();
      if (!mounted) return;
      if (ok) {
        _startCooldown();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Novo e-mail de confirmação enviado para ${widget.user['email']}!'
                : (AuthService.lastError ?? 'Não foi possível reenviar agora.'),
          ),
          backgroundColor: ok ? AppColors.success : AppColors.dangerDark,
        ),
      );
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  Future<void> _voltarLogin() async {
    await CloudSyncService.detachUser();
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = (widget.user['email'] ?? '').toString();
    final nome = (widget.user['nome'] ?? 'Maker').toString();

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: context.isDark
                ? const [Color(0xFF090D16), Color(0xFF0F172A), Color(0xFF1E1B4B)]
                : const [Color(0xFFEEF2FF), Color(0xFFF8FAFC), Color(0xFFE0E7FF)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                    side: BorderSide(color: context.appBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              gradient: AppColors.accentGradient,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              Icons.mark_email_unread_rounded,
                              size: 34,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Confirme seu e-mail',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: context.appTextPrimary,
                              ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Olá, $nome! Enviamos um link oficial de confirmação para:',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.appTextSecondary, fontSize: 13.5),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: context.appTint(AppColors.primary),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: context.appTintBorder(AppColors.primary)),
                          ),
                          child: Text(
                            email,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: context.appPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Clique no link recebido no seu e-mail (verifique também a caixa de Spam) e depois toque no botão abaixo para liberar o acesso à sua conta.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.appTextSecondary,
                            fontSize: 12.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 22),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            key: const Key('btn_ja_confirmei_email'),
                            onPressed: _isChecking ? null : _verificarAgora,
                            icon: _isChecking
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.verified_rounded),
                            label: Text(_isChecking ? 'Verificando...' : 'Já confirmei meu e-mail'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          key: const Key('btn_reenviar_verificacao'),
                          onPressed: (_isResending || _cooldownSeconds > 0) ? null : _reenviarEmail,
                          icon: const Icon(Icons.send_rounded, size: 17),
                          label: Text(
                            _cooldownSeconds > 0
                                ? 'Aguarde ${_cooldownSeconds}s para reenviar'
                                : _isResending
                                    ? 'Reenviando...'
                                    : 'Reenviar e-mail de confirmação',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _voltarLogin,
                          child: const Text('Voltar ao Login / Usar outra conta'),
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
    );
  }
}
