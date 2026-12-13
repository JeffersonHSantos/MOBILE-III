import 'package:flutter/material.dart';
import '../services/app_update_service.dart';
import 'app_ui.dart';

/// Envolve o app para exibir um banner discreto no topo sempre que uma nova versão
/// for publicada no Firebase Hosting, permitindo recarregar em 1 clique sem perder dados.
class AppUpdateBannerHost extends StatelessWidget {
  final Widget child;

  const AppUpdateBannerHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppUpdateService.updateAvailable,
      builder: (context, hasUpdate, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: AppUpdateService.bannerDismissed,
          builder: (context, dismissed, _) {
            final showBanner = hasUpdate && !dismissed;
            return Column(
              children: [
                if (showBanner) const _UpdateBannerBar(),
                Expanded(child: child),
              ],
            );
          },
        );
      },
    );
  }
}

class _UpdateBannerBar extends StatelessWidget {
  const _UpdateBannerBar();

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('banner_app_update_available'),
      color: AppColors.primary,
      elevation: 3,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: ValueListenableBuilder<bool>(
            valueListenable: AppUpdateService.isReloading,
            builder: (context, reloading, _) {
              return Row(
                children: [
                  const Icon(
                    Icons.system_update_alt_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'O aplicativo foi atualizado!',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Toque em Atualizar agora ou feche e abra o app novamente.',
                          style: TextStyle(
                            color: Color(0xFFE0E7FF),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    key: const Key('btn_atualizar_app_agora'),
                    onPressed: reloading ? null : () => AppUpdateService.applyUpdateNow(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: reloading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            'Atualizar agora',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                  ),
                  IconButton(
                    key: const Key('btn_dispensar_banner_update'),
                    tooltip: 'Atualizar mais tarde',
                    visualDensity: VisualDensity.compact,
                    onPressed: reloading ? null : AppUpdateService.dismissBanner,
                    icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 19),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
