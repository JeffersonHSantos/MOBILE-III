import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/pix_service.dart';
import 'app_ui.dart';

/// Card reutilizável que exibe o QR Code Pix oficial (BR Code EMV + CRC16),
/// botão "Pix Copia e Cola" e, quando configurada, o botão de pagamento
/// no Cartão via InfinitePay (`https://pay.infinitepay.io/<tag>`).
class PixPaymentCard extends StatelessWidget {
  final String? pixChave;
  final String? pixCidade;
  final String? infinitePayHandle;
  final String merchantName;
  final double amount;
  final String? txId;
  final String? projectTitle;
  final bool showWhatsAppSendButton;

  const PixPaymentCard({
    super.key,
    required this.pixChave,
    required this.pixCidade,
    required this.infinitePayHandle,
    required this.merchantName,
    required this.amount,
    this.txId,
    this.projectTitle,
    this.showWhatsAppSendButton = false,
  });

  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  @override
  Widget build(BuildContext context) {
    final brCode = (pixChave != null && pixChave!.trim().isNotEmpty)
        ? PixService.buildBrCode(
            pixKey: pixChave!,
            merchantName: merchantName,
            merchantCity: (pixCidade != null && pixCidade!.trim().isNotEmpty) ? pixCidade! : 'BRASIL',
            amount: amount > 0 ? amount : null,
            txId: txId,
          )
        : null;
    final infinitePayUrl = PixService.buildInfinitePayUrl(infinitePayHandle);

    if (brCode == null && infinitePayUrl == null) {
      return const SizedBox.shrink();
    }

    return Container(
      key: const Key('card_pix_infinitepay'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.appCardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.pix_rounded, color: AppColors.success, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pagamento Rápido (Pix / InfinitePay)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                    ),
                    Text(
                      amount > 0
                          ? 'Valor da cobrança: ${_currency.format(amount)}'
                          : 'Pague via Pix ou Cartão',
                      style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (brCode != null) ...[
            const SizedBox(height: 14),
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.black12),
                ),
                child: BarcodeWidget(
                  key: const Key('qr_pix_brcode'),
                  barcode: Barcode.qrCode(errorCorrectLevel: BarcodeQRCorrectionLevel.medium),
                  data: brCode,
                  width: 176,
                  height: 176,
                  color: Colors.black,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Aponte a câmera no app do seu banco ou copie o código Pix abaixo:',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              key: const Key('btn_copiar_pix_brcode'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: brCode));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Pix Copia e Cola copiado! Cole no app do banco para pagar.'),
                    backgroundColor: AppColors.successDark,
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copiar Pix Copia e Cola'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            if (showWhatsAppSendButton) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('btn_enviar_pix_whatsapp'),
                onPressed: () async {
                  final ref = (txId != null && txId!.trim().isNotEmpty) ? ' ($txId)' : '';
                  final proj = (projectTitle != null && projectTitle!.trim().isNotEmpty)
                      ? ' — *${projectTitle!.trim()}*'
                      : '';
                  final msg = StringBuffer()
                    ..writeln('Olá! Segue o *Pix Copia e Cola*$ref$proj no valor de *${_currency.format(amount)}*:')
                    ..writeln()
                    ..writeln(brCode);
                  if (infinitePayUrl != null) {
                    msg
                      ..writeln()
                      ..writeln('Se preferir pagar no *Cartão (InfinitePay)*: $infinitePayUrl');
                  }
                  final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg.toString())}');
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.chat_rounded, size: 17, color: Color(0xFF16A34A)),
                label: const Text('Enviar Pix no WhatsApp'),
              ),
            ],
          ],
          if (infinitePayUrl != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('btn_pagar_infinitepay'),
              onPressed: () async {
                final uri = Uri.tryParse(infinitePayUrl);
                if (uri != null && uri.scheme == 'https') {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              icon: const Icon(Icons.credit_card_rounded, size: 18),
              label: const Text('Pagar no Cartão / Link InfinitePay'),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.appPrimary,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Após o pagamento, envie o comprovante para confirmação do pedido no estúdio.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: context.appTextSecondary),
          ),
        ],
      ),
    );
  }
}

/// Abre um modal de cobrança Pix / InfinitePay para um orçamento específico.
Future<void> showPixChargeDialog(
  BuildContext context, {
  required String? pixChave,
  required String? pixCidade,
  required String? infinitePayHandle,
  required String merchantName,
  required double amount,
  required String txId,
  required String projectTitle,
}) async {
  final hasPix = pixChave != null && pixChave.trim().isNotEmpty;
  final hasInf = PixService.buildInfinitePayUrl(infinitePayHandle) != null;

  if (!hasPix && !hasInf) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.pix_rounded, color: AppColors.success),
            SizedBox(width: 8),
            Expanded(child: Text('Configure sua Chave Pix')),
          ],
        ),
        content: const Text(
          'Cadastre sua Chave Pix (da conta InfinitePay ou banco) e/ou sua InfiniteTag em '
          'Configurações → Aparência & Identidade da Empresa para gerar o QR Code com valor exato.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Cobrança — $txId',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PixPaymentCard(
                pixChave: pixChave,
                pixCidade: pixCidade,
                infinitePayHandle: infinitePayHandle,
                merchantName: merchantName,
                amount: amount,
                txId: txId,
                projectTitle: projectTitle,
                showWhatsAppSendButton: true,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
