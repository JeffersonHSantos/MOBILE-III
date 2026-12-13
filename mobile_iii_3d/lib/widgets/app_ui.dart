import 'package:flutter/material.dart';

/// Paleta unificada e tokens visuais do 3D Calc & ERP (Modo Claro + Modo Escuro).
class AppColors {
  static const primary = Color(0xFF4F46E5);
  static const primaryLight = Color(0xFF6366F1);
  static const primarySoft = Color(0xFF818CF8);
  static const cyan = Color(0xFF06B6D4);
  static const cyanBright = Color(0xFF22D3EE);

  static const navy = Color(0xFF0F172A);
  static const navyIndigo = Color(0xFF1E1B4B);

  // Paleta Modo Claro — Bege Quente Editorial (mais conforto visual e contraste refinado)
  static const lightAppBar = Color(0xFF282019);
  static const lightBg = Color(0xFFF2EAE0);
  static const lightCard = Color(0xFFFCF8F2);
  static const lightSurfaceAlt = Color(0xFFEAE0D0);
  static const lightBorder = Color(0xFFD9CCB6);
  static const lightTextPrimary = Color(0xFF231C14);
  static const lightTextSecondary = Color(0xFF6B5D4D);

  static const darkBg = Color(0xFF090D16);
  static const darkCard = Color(0xFF111827);
  static const darkSurfaceAlt = Color(0xFF0F172A);
  static const darkBorder = Color(0xFF1E293B);
  static const darkTextPrimary = Color(0xFFF8FAFC);
  static const darkTextSecondary = Color(0xFF94A3B8);

  static const success = Color(0xFF10B981);
  static const successDark = Color(0xFF059669);
  static const warning = Color(0xFFF59E0B);
  static const warningDark = Color(0xFFD97706);
  static const danger = Color(0xFFEF4444);
  static const dangerDark = Color(0xFFDC2626);
  static const info = Color(0xFF0284C7);
  static const purple = Color(0xFF8B5CF6);

  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF1E293B)],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF4F46E5), Color(0xFF06B6D4)],
  );
}

/// Extensão prática no BuildContext para manter contraste perfeito no Claro e Escuro.
extension AppThemeX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  Color get appBg => isDark ? AppColors.darkBg : AppColors.lightBg;
  Color get appCardBg => isDark ? AppColors.darkCard : AppColors.lightCard;
  Color get appSurfaceAlt => isDark ? AppColors.darkSurfaceAlt : AppColors.lightSurfaceAlt;
  Color get appBorder => isDark ? AppColors.darkBorder : AppColors.lightBorder;
  Color get appTextPrimary => isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
  Color get appTextSecondary => isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
  Color get appPrimary => isDark ? AppColors.primarySoft : AppColors.primary;

  Color appTint(Color color, {double lightAlpha = 0.10, double darkAlpha = 0.18}) {
    return color.withValues(alpha: isDark ? darkAlpha : lightAlpha);
  }

  Color appTintBorder(Color color, {double lightAlpha = 0.30, double darkAlpha = 0.45}) {
    return color.withValues(alpha: isDark ? darkAlpha : lightAlpha);
  }
}

/// Helper para alinhamento tabular em números financeiros, pesos e tempos.
TextStyle tabularStyle(
  TextStyle base, {
  Color? color,
  double? fontSize,
  FontWeight? fontWeight,
}) {
  return base.copyWith(
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Badge de status semântico com contraste automático nos modos Claro e Escuro.
class AppStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  final bool compact;

  const AppStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = context.isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: context.appTint(color, lightAlpha: 0.12, darkAlpha: 0.22),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: context.appTintBorder(color, lightAlpha: 0.35, darkAlpha: 0.50),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 12 : 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 10.5 : 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cabeçalho de seção padronizado com ícone destacado e ação opcional.
class AppSectionHeader extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const AppSectionHeader({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = iconColor ?? context.appPrimary;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: context.appTint(c),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: c),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: context.appTextPrimary,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.appTextSecondary,
                  ),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Estado vazio elegante para listas sem registros.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? action;

  const AppEmptyState({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final accent = iconColor ?? context.appPrimary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: context.appTint(accent, lightAlpha: 0.10, darkAlpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.appTintBorder(accent, lightAlpha: 0.25, darkAlpha: 0.35),
                ),
              ),
              child: Icon(icon, size: 42, color: accent),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: context.appTextPrimary,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: context.appTextSecondary,
                  height: 1.4,
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Diálogo padronizado de confirmação de exclusão para evitar perdas acidentais.
Future<bool> showConfirmDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Excluir',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.danger.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: Text(message, style: const TextStyle(height: 1.45)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancelar'),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.delete_forever_rounded, size: 18),
          label: Text(confirmLabel),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.dangerDark,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    ),
  );
  return result == true;
}

/// Messenger global de avisos (SnackBar) que:
/// - exibe sempre o botão "X" para fechamento imediato;
/// - reduz a duração padrão de 4s para 2,8s (máx. 4,5s);
/// - limpa avisos anteriores para não formar fila demorada;
/// - garante `persist: false` mesmo em avisos com botão de ação.
class AppScaffoldMessenger extends ScaffoldMessenger {
  const AppScaffoldMessenger({super.key, required super.child});

  static const Duration defaultDuration = Duration(milliseconds: 2800);
  static const Duration maxDuration = Duration(milliseconds: 4500);

  @override
  ScaffoldMessengerState createState() => AppScaffoldMessengerState();
}

class AppScaffoldMessengerState extends ScaffoldMessengerState {
  static const Duration _flutterDefaultDuration = Duration(milliseconds: 4000);

  Duration _normalizeDuration(SnackBar snackBar) {
    final original = snackBar.duration;
    if (original == _flutterDefaultDuration) {
      return AppScaffoldMessenger.defaultDuration;
    }
    if (original > AppScaffoldMessenger.maxDuration) {
      return AppScaffoldMessenger.maxDuration;
    }
    return original;
  }

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    clearSnackBars();

    final normalized = SnackBar(
      key: snackBar.key,
      content: snackBar.content,
      backgroundColor: snackBar.backgroundColor,
      elevation: snackBar.elevation,
      margin: snackBar.margin,
      padding: snackBar.padding,
      width: snackBar.width,
      shape: snackBar.shape,
      hitTestBehavior: snackBar.hitTestBehavior,
      behavior: snackBar.behavior,
      action: snackBar.action,
      actionOverflowThreshold: snackBar.actionOverflowThreshold,
      showCloseIcon: snackBar.showCloseIcon ?? true,
      closeIconColor: snackBar.closeIconColor ?? Colors.white,
      duration: _normalizeDuration(snackBar),
      persist: false,
      animation: snackBar.animation,
      onVisible: snackBar.onVisible,
      dismissDirection: snackBar.dismissDirection ?? DismissDirection.horizontal,
      clipBehavior: snackBar.clipBehavior,
    );

    return super.showSnackBar(
      normalized,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
  }
}
