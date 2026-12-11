import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../services/company_settings_service.dart';
import '../../../widgets/app_ui.dart';
import '../../auth/screens/login_screen.dart';

/// Dados públicos decodificados do link compartilhável `/orcamento?q=<base64url>`.
class PublicQuoteData {
  final String projeto;
  final String materiaisResumo;
  final int tempoMinutos;
  final double valorFinal;
  final int quantidadePecas;
  final double? valorUnitario;
  final double? alturaMm;
  final String formaPagamento;
  final int validadeDias;

  const PublicQuoteData({
    required this.projeto,
    required this.materiaisResumo,
    required this.tempoMinutos,
    required this.valorFinal,
    this.quantidadePecas = 1,
    this.valorUnitario,
    this.alturaMm,
    this.formaPagamento = 'Pix',
    this.validadeDias = 15,
  });

  String? get alturaFormatadaCm {
    if (alturaMm == null || alturaMm! <= 0) return null;
    final cm = alturaMm! / 10.0;
    return '${cm.toStringAsFixed(1).replaceAll('.', ',')} cm';
  }

  String get tempoFormatado {
    final h = tempoMinutos ~/ 60;
    final m = tempoMinutos % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}min';
  }

  static PublicQuoteData? tryDecode(String? encodedQ) {
    if (encodedQ == null || encodedQ.trim().isEmpty) return null;
    try {
      final normalized = base64Url.normalize(encodedQ.trim());
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final projeto = (map['p'] ?? '').toString().trim();
      final valor = (map['v'] as num?)?.toDouble();
      if (projeto.isEmpty || valor == null) return null;

      final qtd = ((map['q'] as num?)?.toInt() ?? 1).clamp(1, 9999);
      return PublicQuoteData(
        projeto: projeto,
        materiaisResumo: (map['m'] ?? '').toString().trim(),
        tempoMinutos: (map['t'] as num?)?.toInt() ?? 0,
        valorFinal: valor,
        quantidadePecas: qtd,
        valorUnitario: (map['vu'] as num?)?.toDouble(),
        alturaMm: (map['h'] as num?)?.toDouble(),
        formaPagamento: (map['fp'] ?? 'Pix').toString().trim(),
        validadeDias: ((map['val'] as num?)?.toInt() ?? 15).clamp(1, 365),
      );
    } catch (_) {
      return null;
    }
  }

  static PublicQuoteData? fromUri(Uri uri) {
    final direct = uri.queryParameters['q'];
    if (direct != null && direct.isNotEmpty) {
      return tryDecode(direct);
    }
    if (uri.fragment.contains('?')) {
      final fragUri = Uri.tryParse(uri.fragment);
      if (fragUri != null) {
        return tryDecode(fragUri.queryParameters['q']);
      }
    }
    return null;
  }
}

/// Página pública (sem necessidade de login) exibida quando o cliente abre o link do orçamento.
class PublicQuoteScreen extends StatefulWidget {
  final String? encodedPayload;

  const PublicQuoteScreen({super.key, this.encodedPayload});

  @override
  State<PublicQuoteScreen> createState() => _PublicQuoteScreenState();
}

class _PublicQuoteScreenState extends State<PublicQuoteScreen> {
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  CompanySettings? _company;

  @override
  void initState() {
    super.initState();
    _loadCompany();
  }

  Future<void> _loadCompany() async {
    final c = await CompanySettingsService.load();
    if (mounted) {
      setState(() => _company = c);
    }
  }

  Future<void> _aprovarViaWhatsApp(PublicQuoteData data) async {
    final qtdTxt = data.quantidadePecas > 1 ? ' (${data.quantidadePecas} un)' : '';
    final msg = 'Olá! Gostaria de *aprovar* o orçamento de impressão 3D:\n'
        '• Projeto: ${data.projeto}$qtdTxt\n'
        '• Valor: ${_currency.format(data.valorFinal)}\n'
        '• Pagamento: ${data.formaPagamento}';

    await Clipboard.setData(ClipboardData(text: msg));
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Mensagem de aprovação pronta no WhatsApp (também copiada)!'),
        backgroundColor: AppColors.successDark,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quote = PublicQuoteData.tryDecode(widget.encodedPayload);
    final companyName = _company?.empresaNome ?? 'Impressão 3D Profissional';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Proposta de Impressão 3D'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
            icon: const Icon(Icons.lock_open_rounded, color: Colors.white70, size: 17),
            label: const Text('Área do Gestor', style: TextStyle(color: Colors.white70)),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: quote == null
                  ? _buildInvalidState(context)
                  : _buildQuoteCard(context, quote, companyName),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInvalidState(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: AppEmptyState(
          icon: Icons.link_off_rounded,
          iconColor: AppColors.warningDark,
          title: 'Link de orçamento inválido ou expirado',
          subtitle:
              'Verifique se o endereço foi copiado por completo ou solicite um novo orçamento ao vendedor.',
          action: ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
            icon: const Icon(Icons.login_rounded),
            label: const Text('Ir para o Sistema'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuoteCard(BuildContext context, PublicQuoteData quote, String companyName) {
    final unitValue = quote.valorUnitario ??
        (quote.quantidadePecas > 1 ? quote.valorFinal / quote.quantidadePecas : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Cabeçalho comercial
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0F172A), Color(0xFF312E81), Color(0xFF4F46E5)],
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.25),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _company?.logoBytes != null
                        ? Image.memory(_company!.logoBytes!, fit: BoxFit.contain)
                        : const Icon(Icons.view_in_ar_rounded, color: AppColors.primary, size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ORÇAMENTO DE IMPRESSÃO 3D',
                          style: TextStyle(
                            color: AppColors.cyanBright,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          companyName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                quote.projeto,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (quote.quantidadePecas > 1)
                    _HeaderPill(
                      icon: Icons.layers_rounded,
                      label: '${quote.quantidadePecas} unidades',
                    ),
                  if (quote.alturaFormatadaCm != null)
                    _HeaderPill(
                      icon: Icons.height_rounded,
                      label: 'Altura ${quote.alturaFormatadaCm}',
                    ),
                  _HeaderPill(
                    icon: Icons.schedule_rounded,
                    label: 'Validade: ${quote.validadeDias} dias',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Detalhes comerciais (sem expor custos internos)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Especificações do Pedido',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                if (quote.quantidadePecas > 1 && unitValue != null)
                  _DetailRow(
                    icon: Icons.confirmation_number_outlined,
                    label: 'Quantidade / Unitário',
                    value: '${quote.quantidadePecas} un • ${_currency.format(unitValue)} / un',
                  ),
                if (quote.alturaFormatadaCm != null)
                  _DetailRow(
                    icon: Icons.straighten_rounded,
                    label: 'Tamanho aproximado (altura)',
                    value: quote.alturaFormatadaCm!,
                  ),
                _DetailRow(
                  icon: Icons.palette_outlined,
                  label: 'Material / Cores',
                  value: quote.materiaisResumo.isEmpty
                      ? 'Conforme especificação'
                      : quote.materiaisResumo,
                ),
                if (quote.tempoMinutos > 0)
                  _DetailRow(
                    icon: Icons.timer_outlined,
                    label: 'Tempo estimado de produção',
                    value: quote.tempoFormatado,
                  ),
                _DetailRow(
                  icon: Icons.payments_outlined,
                  label: 'Forma de pagamento',
                  value: quote.formaPagamento,
                  isLast: true,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Destaque de Valor Total
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.18),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: context.appTintBorder(AppColors.primary, lightAlpha: 0.35, darkAlpha: 0.55),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VALOR FINAL DO ORÇAMENTO',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: context.appTextSecondary,
                      ),
                    ),
                    if (quote.quantidadePecas > 1 && unitValue != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${quote.quantidadePecas}x de ${_currency.format(unitValue)}',
                        style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _currency.format(quote.valorFinal),
                    style: tabularStyle(
                      TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: context.appPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Botão Aprovar via WhatsApp
        ElevatedButton.icon(
          key: const Key('btn_public_quote_aprovar_whatsapp'),
          onPressed: () => _aprovarViaWhatsApp(quote),
          icon: const Icon(Icons.chat_rounded),
          label: const Text('Aprovar Orçamento via WhatsApp'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _HeaderPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _HeaderPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.cyanBright),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool isLast;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.appPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5, color: context.appTextSecondary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 14, color: context.appTextPrimary, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
