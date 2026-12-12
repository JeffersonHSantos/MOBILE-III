import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../services/company_settings_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/theme_service.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/pix_payment_sheet.dart';
import '../../auth/screens/login_screen.dart';

export '../../../services/public_quote_service.dart' show PublicQuoteData;

/// Página pública (sem necessidade de login) exibida quando o cliente abre o link do orçamento.
/// Suporta propostas interativas do Firebase (`/orcamento?id=...`) com foto e botões Aprovar/Recusar,
/// mantendo retrocompatibilidade total com links offline (`/orcamento?q=...`).
class PublicQuoteScreen extends StatefulWidget {
  final String? quoteId;
  final String? encodedPayload;
  final PublicQuoteData? initialData;
  final Future<String?> Function({
    required String quoteId,
    required bool approved,
    String? clientName,
    String? note,
  })? onSubmitDecisionOverride;

  const PublicQuoteScreen({
    super.key,
    this.quoteId,
    this.encodedPayload,
    this.initialData,
    this.onSubmitDecisionOverride,
  });

  @override
  State<PublicQuoteScreen> createState() => _PublicQuoteScreenState();
}

class _PublicQuoteScreenState extends State<PublicQuoteScreen> {
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  CompanySettings? _localCompany;
  PublicQuoteData? _quote;
  bool _isLoading = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    if (widget.initialData != null) {
      _quote = widget.initialData;
      _loadLocalCompany();
      return;
    }

    final decodedOffline = PublicQuoteData.tryDecode(widget.encodedPayload);
    if (decodedOffline != null) {
      _quote = decodedOffline;
      _loadLocalCompany();
      return;
    }

    final qId = widget.quoteId?.trim();
    if (qId != null && qId.isNotEmpty) {
      setState(() => _isLoading = true);
      final fetched = await PublicQuoteService.fetchById(qId);
      if (mounted) {
        setState(() {
          _quote = fetched;
          _isLoading = false;
        });
      }
      _loadLocalCompany();
    }
  }

  Future<void> _loadLocalCompany() async {
    final c = await CompanySettingsService.load();
    if (mounted) {
      setState(() => _localCompany = c);
    }
  }

  String _resolvedCompanyName(PublicQuoteData quote) {
    if (quote.empresaNome != null && quote.empresaNome!.trim().isNotEmpty) {
      return quote.empresaNome!.trim();
    }
    return _localCompany?.empresaNome ?? 'Impressão 3D Profissional';
  }

  Uint8List? _resolvedCompanyLogo(PublicQuoteData quote) {
    return quote.empresaLogoBytes ?? _localCompany?.logoBytes;
  }

  List<Map<String, String>> _resolvedSocials(PublicQuoteData quote) {
    if (quote.empresaRedes.isNotEmpty) return quote.empresaRedes;
    if (_localCompany == null) return const [];
    return _localCompany!.activeSocials
        .map((s) => {'key': s.key, 'label': s.label, 'handle': s.handle.trim()})
        .toList();
  }

  String? _resolvedWhatsApp(PublicQuoteData quote) {
    if (quote.empresaWhatsApp != null && quote.empresaWhatsApp!.trim().isNotEmpty) {
      return quote.empresaWhatsApp!.trim();
    }
    final w = _localCompany?.socials['whatsapp'];
    if (w != null && w.enabled && w.handle.trim().isNotEmpty) {
      return w.handle.trim();
    }
    return null;
  }

  String? _resolvedPixChave(PublicQuoteData quote) {
    final fromQuote = quote.empresaPixChave?.trim();
    if (fromQuote != null && fromQuote.isNotEmpty) return fromQuote;
    final local = _localCompany?.pixChave.trim();
    return (local != null && local.isNotEmpty) ? local : null;
  }

  String? _resolvedPixCidade(PublicQuoteData quote) {
    final fromQuote = quote.empresaPixCidade?.trim();
    if (fromQuote != null && fromQuote.isNotEmpty) return fromQuote;
    final local = _localCompany?.pixCidade.trim();
    return (local != null && local.isNotEmpty) ? local : null;
  }

  String? _resolvedInfinitePay(PublicQuoteData quote) {
    final fromQuote = quote.empresaInfinitePay?.trim();
    if (fromQuote != null && fromQuote.isNotEmpty) return fromQuote;
    final local = _localCompany?.infinitePayHandle.trim();
    return (local != null && local.isNotEmpty) ? local : null;
  }

  Future<void> _abrirWhatsApp(PublicQuoteData quote) async {
    final qtdTxt = (!quote.isSingleCatalogOffer && quote.quantidadePecas > 1)
        ? ' (${quote.quantidadePecas} un)'
        : '';
    final codTxt = (quote.codigoOrcamento != null && quote.codigoOrcamento!.isNotEmpty)
        ? ' (${quote.codigoOrcamento})'
        : '';

    final String msg;
    if (quote.isClosedOrExpired) {
      final expStr = quote.expiresAt != null
          ? DateFormat('dd/MM/yyyy').format(quote.expiresAt!)
          : '';
      msg = 'Olá! Vi que o orçamento de impressão 3D$codTxt (*${quote.projeto}*$qtdTxt)'
          '${expStr.isNotEmpty ? " venceu em $expStr e foi encerrado" : " foi encerrado"}. '
          'Podemos atualizar os valores para fecharmos o pedido?';
    } else {
      final statusMsg = switch (quote.status) {
        'APROVADO' => 'Acabei de *aprovar* o orçamento',
        'RECUSADO' => 'Gostaria de conversar sobre um ajuste no orçamento',
        _ => 'Olá! Gostaria de falar/aprovar o orçamento',
      };
      msg = '$statusMsg de impressão 3D$codTxt:\n'
          '• Projeto: ${quote.projeto}$qtdTxt\n'
          '• Valor: ${_currency.format(quote.valorFinal)}\n'
          '• Pagamento: ${quote.formaPagamento}';
    }

    await Clipboard.setData(ClipboardData(text: msg));
    final phoneDigits = PublicQuoteService.normalizeWhatsAppDigits(_resolvedWhatsApp(quote));
    final base = phoneDigits != null ? 'https://wa.me/$phoneDigits' : 'https://wa.me/';
    final uri = Uri.parse('$base?text=${Uri.encodeComponent(msg)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Mensagem pronta no WhatsApp (também copiada)!'),
        backgroundColor: AppColors.successDark,
      ),
    );
  }

  Future<void> _abrirCanalSocial(Map<String, String> social) async {
    final key = (social['key'] ?? '').toLowerCase();
    final handle = (social['handle'] ?? '').trim();
    if (handle.isEmpty) return;

    Uri? uri;
    final lowerHandle = handle.toLowerCase();
    if (lowerHandle.startsWith('http://') || lowerHandle.startsWith('https://')) {
      uri = Uri.tryParse(handle);
    } else if (RegExp(r'^[a-z][a-z0-9+\-.]*:').hasMatch(lowerHandle)) {
      // Bloqueia esquemas potencialmente perigosos (javascript:, data:, etc.)
      uri = null;
    } else if (key == 'whatsapp') {
      final digits = PublicQuoteService.normalizeWhatsAppDigits(handle);
      if (digits != null) uri = Uri.parse('https://wa.me/$digits');
    } else if (key == 'instagram') {
      final user = handle.replaceFirst('@', '').trim();
      if (user.isNotEmpty) uri = Uri.parse('https://instagram.com/$user');
    } else if (key == 'tiktok') {
      final user = handle.replaceFirst('@', '').trim();
      if (user.isNotEmpty) uri = Uri.parse('https://www.tiktok.com/@$user');
    } else if (key == 'facebook') {
      final user = handle.replaceFirst('@', '').trim();
      if (user.isNotEmpty) uri = Uri.parse('https://facebook.com/$user');
    } else if (key == 'website') {
      uri = Uri.tryParse('https://$handle');
    }

    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (opened) return;
    }

    await Clipboard.setData(ClipboardData(text: handle));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Contato copiado: $handle'),
        backgroundColor: AppColors.primary,
      ),
    );
  }

  Future<void> _baixarPdf(PublicQuoteData quote) async {
    final exportData = QuoteExportData(
      projeto: quote.projeto,
      materiaisResumo: quote.materiaisResumo,
      tempoMinutos: quote.tempoMinutos,
      valorFinal: quote.valorFinal,
      valorOriginalSemDesconto: quote.valorOriginalSemDesconto,
      kitItems: quote.kitItems,
      canalNome: quote.canalNome,
      formaPagamento: quote.formaPagamento,
      validadeDias: quote.validadeDias,
      quantidadePecas: quote.quantidadePecas,
      valorUnitario: quote.valorUnitario,
      alturaMm: quote.alturaMm,
      pesoGramas: quote.pesoGramas,
      thumbnailBytes: quote.thumbnailBytes,
      codigoOrcamento: quote.codigoOrcamento,
      clienteNome: quote.clienteNome,
      isCatalogItem: quote.isCatalogItem,
      estoqueDisponivel: quote.estoqueDisponivel,
    );

    await QuoteExportService.exportPdf(
      context,
      exportData,
      overrideCompanyName: _resolvedCompanyName(quote),
      overrideCompanyLogoBytes: _resolvedCompanyLogo(quote),
      overrideSocials: _resolvedSocials(quote),
      overridePixChave: _resolvedPixChave(quote),
      overridePixCidade: _resolvedPixCidade(quote),
      overrideInfinitePay: _resolvedInfinitePay(quote),
    );
  }

  Future<void> _abrirDialogDecisao(PublicQuoteData quote, {required bool approved}) async {
    if (!quote.isInteractive) return;

    final hasPayment = _resolvedPixChave(quote) != null || _resolvedInfinitePay(quote) != null;
    final result = await showDialog<({String name, String note})>(
      context: context,
      builder: (_) => _ClientDecisionDialog(
        approved: approved,
        initialName: quote.clienteNome ?? '',
        isBuyMode: quote.isReadyToBuy,
        hasPaymentOptions: hasPayment,
      ),
    );

    if (result == null || !mounted) return;

    setState(() => _isSubmitting = true);
    final submitFn = widget.onSubmitDecisionOverride ?? PublicQuoteService.submitClientDecision;
    final err = await submitFn(
      quoteId: quote.id!,
      approved: approved,
      clientName: result.name,
      note: result.note,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), backgroundColor: AppColors.dangerDark),
      );
      return;
    }

    setState(() {
      _quote = quote.copyWith(
        status: approved ? 'APROVADO' : 'RECUSADO',
        clientDecisionAt: DateTime.now(),
        clientDecisionBy: result.name,
        clientDecisionNote: result.note,
      );
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          approved
              ? (quote.isReadyToBuy
                  ? 'Compra iniciada! Conclua o pagamento abaixo e aguarde a confirmação do estúdio.'
                  : 'Orçamento aprovado! O estúdio foi notificado automaticamente.')
              : 'Resposta registrada. Obrigado pelo retorno!',
        ),
        backgroundColor: approved ? AppColors.successDark : AppColors.navy,
      ),
    );
  }

  void _abrirZoomFoto(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                color: Colors.black87,
                constraints: const BoxConstraints(maxWidth: 760, maxHeight: 620),
                child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForSocial(String key) {
    switch (key) {
      case 'instagram':
        return Icons.camera_alt_outlined;
      case 'whatsapp':
        return Icons.chat_rounded;
      case 'facebook':
        return Icons.facebook_rounded;
      case 'discord':
        return Icons.headset_mic_rounded;
      case 'tiktok':
        return Icons.music_note_rounded;
      default:
        return Icons.language_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    final companyName = quote != null ? _resolvedCompanyName(quote) : (_localCompany?.empresaNome ?? 'Proposta 3D');
    final companyLogo = quote != null ? _resolvedCompanyLogo(quote) : _localCompany?.logoBytes;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
              ),
              clipBehavior: Clip.antiAlias,
              child: companyLogo != null
                  ? Image.memory(companyLogo, fit: BoxFit.contain)
                  : const Icon(Icons.view_in_ar_rounded, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                companyName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: ThemeService.themeMode,
            builder: (_, mode, _) => IconButton(
              tooltip: mode == ThemeMode.dark ? 'Modo Claro' : 'Modo Escuro',
              icon: Icon(
                mode == ThemeMode.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                color: AppColors.cyanBright,
                size: 20,
              ),
              onPressed: () => ThemeService.toggle(),
            ),
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
            icon: const Icon(Icons.lock_open_rounded, color: Colors.white70, size: 16),
            label: const Text('Área do Gestor', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 14),
                    Text('Carregando proposta de impressão 3D...'),
                  ],
                ),
              )
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 36),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 660),
                    child: quote == null
                        ? _buildInvalidState(context)
                        : _buildProposalBody(context, quote, companyName),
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

  Widget _buildProposalBody(BuildContext context, PublicQuoteData quote, String companyName) {
    final isCatalogSingle = quote.isSingleCatalogOffer;
    final unitValue = isCatalogSingle
        ? null
        : (quote.valorUnitario ??
            (quote.quantidadePecas > 1 ? quote.valorFinal / quote.quantidadePecas : null));
    final createdAt = quote.createdAt ?? DateTime.now();
    final expiresAt = quote.expiresAt ?? createdAt.add(Duration(days: quote.validadeDias));
    final dateFmt = DateFormat('dd/MM/yyyy');
    final socials = _resolvedSocials(quote);
    final isClosed = quote.isClosedOrExpired;
    final diasRestantes = quote.diasRestantes;

    final (statusLabel, statusColor, statusIcon) = switch (quote.status) {
      'APROVADO' => ('Orçamento Aprovado', AppColors.success, Icons.check_circle_rounded),
      'RECUSADO' => ('Orçamento Recusado', AppColors.danger, Icons.cancel_rounded),
      'CANCELADO' => ('Orçamento Encerrado', const Color(0xFF64748B), Icons.block_rounded),
      'EXPIRADO' => ('Orçamento Encerrado', AppColors.danger, Icons.event_busy_rounded),
      _ => quote.isExpired
          ? ('Orçamento Encerrado', AppColors.danger, Icons.event_busy_rounded)
          : ('Aguardando Aprovação', AppColors.warningDark, Icons.hourglass_top_rounded),
    };

    final int? estDisp = quote.estoqueDisponivel;
    final ({String label, Color color, IconData icon, String tileValue, String tileSub})? stockInfo =
        estDisp == null
            ? null
            : estDisp <= 0
                ? (
                    label: 'Sob encomenda',
                    color: AppColors.info,
                    icon: Icons.schedule_rounded,
                    tileValue: 'Sob encomenda',
                    tileSub: 'Produzido após confirmação',
                  )
                : estDisp == 1
                    ? (
                        label: 'Última unidade em estoque!',
                        color: AppColors.warningDark,
                        icon: Icons.warning_amber_rounded,
                        tileValue: '1 unidade',
                        tileSub: 'Última unidade disponível!',
                      )
                    : estDisp <= 3
                        ? (
                            label: 'Últimas $estDisp un em estoque!',
                            color: AppColors.warningDark,
                            icon: Icons.warning_amber_rounded,
                            tileValue: '$estDisp unidades',
                            tileSub: 'Restam poucas unidades!',
                          )
                        : (
                            label: 'Em estoque: $estDisp un',
                            color: AppColors.success,
                            icon: Icons.inventory_2_rounded,
                            tileValue: '$estDisp unidades',
                            tileSub: 'Disponível para pronta entrega',
                          );

    final specItems = <_SpecTileData>[
      if (isCatalogSingle) ...[
        if (stockInfo != null)
          _SpecTileData(
            icon: stockInfo.icon,
            color: stockInfo.color,
            label: 'Estoque Disponível',
            value: stockInfo.tileValue,
            subValue: stockInfo.tileSub,
          ),
      ] else ...[
        _SpecTileData(
          icon: Icons.layers_rounded,
          color: AppColors.primary,
          label: 'Quantidade',
          value: quote.quantidadePecas > 1
              ? '${quote.quantidadePecas} unidades'
              : '1 unidade',
          subValue: (quote.quantidadePecas > 1 && unitValue != null)
              ? '${_currency.format(unitValue)} / un'
              : null,
        ),
        if (stockInfo != null)
          _SpecTileData(
            icon: stockInfo.icon,
            color: stockInfo.color,
            label: 'Estoque Disponível',
            value: stockInfo.tileValue,
            subValue: stockInfo.tileSub,
          ),
      ],
      _SpecTileData(
        icon: Icons.palette_outlined,
        color: AppColors.cyan,
        label: 'Material / Cores',
        value: quote.materiaisResumo.isEmpty ? 'Conforme especificação' : quote.materiaisResumo,
      ),
      if (quote.alturaFormatadaCm != null)
        _SpecTileData(
          icon: Icons.height_rounded,
          color: AppColors.purple,
          label: 'Tamanho (Altura)',
          value: 'Altura ${quote.alturaFormatadaCm}',
        ),
      if (!isCatalogSingle && quote.pesoGramas != null && quote.pesoGramas! > 0)
        _SpecTileData(
          icon: Icons.scale_outlined,
          color: AppColors.info,
          label: 'Peso Estimado',
          value: '${quote.pesoGramas!.toStringAsFixed(1).replaceAll('.', ',')} g',
        ),
      if (quote.tempoMinutos > 0 && !(isCatalogSingle && (estDisp ?? 0) > 0))
        _SpecTileData(
          icon: Icons.schedule_rounded,
          color: AppColors.warningDark,
          label: 'Tempo de Produção',
          value: quote.tempoFormatado,
        ),
      _SpecTileData(
        icon: Icons.payments_outlined,
        color: AppColors.success,
        label: 'Pagamento',
        value: quote.formaPagamento,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. HERO EDITORIAL COM FOTO DA PEÇA E STATUS AO VIVO
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: context.appBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Faixa superior de assinatura visual
              Container(
                height: 6,
                decoration: const BoxDecoration(gradient: AppColors.accentGradient),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppStatusBadge(
                          label: quote.codigoOrcamento != null && quote.codigoOrcamento!.isNotEmpty
                              ? 'PROPOSTA ${quote.codigoOrcamento}'
                              : 'PROPOSTA DE IMPRESSÃO 3D',
                          color: AppColors.primary,
                          icon: Icons.auto_awesome_rounded,
                        ),
                        AppStatusBadge(
                          key: const Key('badge_public_quote_status'),
                          label: statusLabel,
                          color: statusColor,
                          icon: statusIcon,
                        ),
                        if (stockInfo != null)
                          AppStatusBadge(
                            key: const Key('badge_public_quote_estoque'),
                            label: stockInfo.label,
                            color: stockInfo.color,
                            icon: stockInfo.icon,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      quote.projeto,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: context.appTextPrimary,
                          ),
                    ),
                    if (quote.clienteNome != null && quote.clienteNome!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Preparado especialmente para ${quote.clienteNome}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.appPrimary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      isClosed
                          ? 'Emissão: ${dateFmt.format(createdAt)}  •  Encerrado em ${dateFmt.format(expiresAt)}'
                          : 'Emissão: ${dateFmt.format(createdAt)}  •  Validade: ${quote.validadeDias} dias (até ${dateFmt.format(expiresAt)})',
                      style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                    ),
                    if (!isClosed &&
                        quote.status == 'PENDENTE' &&
                        diasRestantes != null &&
                        diasRestantes >= 0 &&
                        diasRestantes <= 3) ...[
                      const SizedBox(height: 8),
                      AppStatusBadge(
                        key: const Key('badge_public_quote_urgency'),
                        label: diasRestantes == 0
                            ? 'Último dia de validade!'
                            : diasRestantes == 1
                                ? 'Vence amanhã'
                                : 'Expira em $diasRestantes dias',
                        color: diasRestantes == 0 ? AppColors.danger : AppColors.warningDark,
                        icon: Icons.schedule_rounded,
                        compact: true,
                      ),
                    ],
                  ],
                ),
              ),
              if (quote.thumbnailBytes != null && quote.thumbnailBytes!.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: InkWell(
                    key: const Key('public_quote_photo'),
                    onTap: () => _abrirZoomFoto(context, quote.thumbnailBytes!),
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      height: 230,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: context.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: context.appBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(quote.thumbnailBytes!, fit: BoxFit.contain),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.zoom_in_rounded, color: Colors.white, size: 14),
                                  SizedBox(width: 4),
                                  Text(
                                    'Ampliar foto',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 1.5 ITENS DO CONJUNTO / KIT (quando aplicável)
        if (quote.kitItems.isNotEmpty) ...[
          Card(
            key: const Key('card_public_quote_kit_items'),
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.inventory_2_rounded, size: 18, color: AppColors.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Peças incluídas neste Conjunto',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      AppStatusBadge(
                        label: '${quote.kitItems.fold<int>(0, (s, i) => s + i.quantidade)} itens',
                        color: AppColors.primary,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (int i = 0; i < quote.kitItems.length; i++) ...[
                    if (i > 0) Divider(height: 12, color: context.appBorder),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: context.appTint(AppColors.primary),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${quote.kitItems[i].quantidade}x',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: context.appPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            quote.kitItems[i].nome,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                          ),
                        ),
                        Text(
                          _currency.format(quote.kitItems[i].subtotal),
                          style: tabularStyle(
                            TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.appTextSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],

        // 2. GRADE BENTO DE ESPECIFICAÇÕES DO PEDIDO
        LayoutBuilder(
          builder: (context, constraints) {
            final twoCols = constraints.maxWidth >= 420;
            final tileWidth = twoCols ? (constraints.maxWidth - 10) / 2 : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: specItems
                  .map((item) => SizedBox(width: tileWidth, child: _SpecBentoTile(item: item)))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 16),

        // 3. BANNER DE INVESTIMENTO FINAL (OU AVISO DE ORÇAMENTO ENCERRADO)
        if (isClosed)
          Card(
            key: const Key('card_public_quote_expired'),
            margin: EdgeInsets.zero,
            color: context.appTint(AppColors.danger, lightAlpha: 0.06, darkAlpha: 0.14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: context.appTintBorder(AppColors.danger), width: 1.4),
            ),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: context.appTint(AppColors.danger, lightAlpha: 0.14, darkAlpha: 0.24),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.event_busy_rounded, color: AppColors.danger, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              quote.status == 'CANCELADO'
                                  ? 'Este orçamento foi cancelado'
                                  : 'Este orçamento venceu e foi encerrado',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                                color: context.appTextPrimary,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'O prazo de validade encerrou em ${dateFmt.format(expiresAt)}. Os valores e a disponibilidade de filamentos podem ter sido atualizados — entre em contato pelos nossos canais abaixo para receber um novo orçamento atualizado!',
                              style: TextStyle(
                                fontSize: 13,
                                color: context.appTextSecondary,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton.icon(
                    key: const Key('btn_public_quote_solicitar_atualizacao'),
                    onPressed: () => _abrirWhatsApp(quote),
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('Solicitar Novo Orçamento no WhatsApp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (socials.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Outros meios de contato de $companyName:',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.appTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: socials.map((s) {
                        return ActionChip(
                          avatar: Icon(_iconForSocial(s['key'] ?? ''), size: 15, color: context.appPrimary),
                          label: Text(
                            s['handle'] ?? '',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          onPressed: () => _abrirCanalSocial(s),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF3730A3)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.24),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isCatalogSingle
                                ? 'VALOR DO PRODUTO'
                                : 'VALOR FINAL DO ORÇAMENTO',
                            style: const TextStyle(
                              color: AppColors.cyanBright,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (quote.valorOriginalSemDesconto != null &&
                              quote.valorOriginalSemDesconto! > quote.valorFinal + 0.01) ...[
                            Text(
                              'De ${_currency.format(quote.valorOriginalSemDesconto!)} • Economia de ${_currency.format(quote.valorOriginalSemDesconto! - quote.valorFinal)} no conjunto',
                              style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                          ],
                          Text(
                            (!isCatalogSingle && quote.quantidadePecas > 1 && unitValue != null)
                                ? '${quote.quantidadePecas}x de ${_currency.format(unitValue)} (${quote.formaPagamento})'
                                : (isCatalogSingle && stockInfo != null)
                                    ? '${stockInfo.label} • ${quote.formaPagamento}'
                                    : 'Condição: ${quote.formaPagamento}',
                            style: const TextStyle(color: Color(0xFFC7D2FE), fontSize: 12.5),
                          ),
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
                            const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(color: Colors.white.withValues(alpha: 0.16), height: 1),
                const SizedBox(height: 10),
                const Text(
                  'Valores sujeitos à disponibilidade de filamento em estoque. Prazo de entrega combinado diretamente após a aprovação.',
                  style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // 4. PAINEL INTERATIVO DE DECISÃO DO CLIENTE (COMPRAR / APROVAR / RECUSAR VIA FIREBASE)
          if (quote.isInteractive) ...[
            if (quote.status == 'PENDENTE')
              Card(
                key: const Key('card_client_decision'),
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        quote.isReadyToBuy
                            ? 'Produto em pronta entrega! Deseja comprar?'
                            : 'Aprovar ou solicitar ajuste neste orçamento?',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        quote.isReadyToBuy
                            ? 'Ao clicar em Comprar, o estúdio reserva sua peça e libera as opções de pagamento.'
                            : 'Sua escolha é enviada automaticamente para o estúdio, sem precisar fazer login.',
                        style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                      ),
                      if (_resolvedPixChave(quote) != null || _resolvedInfinitePay(quote) != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('banner_pix_apos_confirmar'),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.success.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.success.withValues(alpha: 0.30)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_open_rounded, size: 16, color: AppColors.successDark),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  quote.isReadyToBuy
                                      ? 'QR Code Pix e pagamento no Cartão (InfinitePay) aparecem logo após clicar em Comprar.'
                                      : 'QR Code Pix e link de pagamento aparecem logo após aprovar o orçamento.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.appTextPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final sideBySide = constraints.maxWidth >= 400;
                          final btnApprove = ElevatedButton.icon(
                            key: const Key('btn_public_quote_aprovar'),
                            onPressed: _isSubmitting
                                ? null
                                : () => _abrirDialogDecisao(quote, approved: true),
                            icon: Icon(
                              quote.isReadyToBuy
                                  ? Icons.shopping_bag_rounded
                                  : Icons.check_circle_rounded,
                              size: 20,
                            ),
                            label: Text(quote.isReadyToBuy ? 'Comprar Agora' : 'Aprovar Orçamento'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.successDark,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                            ),
                          );
                          final btnReject = OutlinedButton.icon(
                            key: const Key('btn_public_quote_recusar'),
                            onPressed: _isSubmitting
                                ? null
                                : () => _abrirDialogDecisao(quote, approved: false),
                            icon: const Icon(Icons.cancel_outlined, size: 19, color: AppColors.danger),
                            label: Text(
                              quote.isReadyToBuy ? 'Recusar' : 'Recusar / Ajuste',
                              style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppColors.danger),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                            ),
                          );

                          if (sideBySide) {
                            return Row(
                              children: [
                                Expanded(flex: 3, child: btnApprove),
                                const SizedBox(width: 10),
                                Expanded(flex: 2, child: btnReject),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              btnApprove,
                              const SizedBox(height: 10),
                              btnReject,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              )
            else if (quote.status == 'APROVADO' || quote.status == 'RECUSADO')
              Container(
                key: const Key('card_client_decision_receipt'),
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: context.appTint(statusColor, lightAlpha: 0.10, darkAlpha: 0.18),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: context.appTintBorder(statusColor)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(statusIcon, color: statusColor, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            quote.status == 'APROVADO'
                                ? (quote.isReadyToBuy
                                    ? 'Pedido Reservado — Aguardando Pagamento!'
                                    : 'Orçamento Aprovado com Sucesso!')
                                : 'Resposta Enviada — Orçamento Recusado',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: context.appTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            quote.status == 'APROVADO'
                                ? ((_resolvedPixChave(quote) != null || _resolvedInfinitePay(quote) != null)
                                    ? 'Use o Pix QR Code ou Cartão abaixo para pagar. A compra é liberada assim que o estúdio confirmar o recebimento.'
                                    : 'O estúdio já recebeu sua confirmação automaticamente. Se quiser combinar pagamento ou entrega agora, toque em Falar no WhatsApp abaixo.')
                                : 'Sua resposta foi registrada e o estúdio já foi avisado. Caso queira um novo orçamento ajustado, chame no WhatsApp.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: context.appTextSecondary,
                              height: 1.4,
                            ),
                          ),
                          if ((quote.clientDecisionBy ?? '').trim().isNotEmpty ||
                              (quote.clientDecisionNote ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              [
                                if ((quote.clientDecisionBy ?? '').trim().isNotEmpty)
                                  'Por: ${quote.clientDecisionBy}',
                                if ((quote.clientDecisionNote ?? '').trim().isNotEmpty)
                                  '"${quote.clientDecisionNote}"',
                              ].join(' • '),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: context.appTextPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],

          // 4.5 PAGAMENTO PIX (QR CODE + COPIA E COLA) & INFINITEPAY
          // Em propostas interativas, só revela após o cliente clicar em Comprar / Aprovar.
          if (quote.status != 'RECUSADO' &&
              (!quote.isInteractive || quote.status == 'APROVADO') &&
              (_resolvedPixChave(quote) != null || _resolvedInfinitePay(quote) != null)) ...[
            PixPaymentCard(
              pixChave: _resolvedPixChave(quote),
              pixCidade: _resolvedPixCidade(quote),
              infinitePayHandle: _resolvedInfinitePay(quote),
              merchantName: companyName,
              amount: quote.valorFinal,
              txId: quote.codigoOrcamento ?? quote.id,
              projectTitle: quote.projeto,
            ),
            const SizedBox(height: 14),
          ],

          // 5. AÇÕES COMPLEMENTARES (WHATSAPP + PDF)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('btn_public_quote_aprovar_whatsapp'),
                  onPressed: () => _abrirWhatsApp(quote),
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(
                    quote.isInteractive
                        ? 'Falar no WhatsApp do Estúdio'
                        : 'Aprovar Orçamento via WhatsApp',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('btn_public_quote_pdf'),
                  onPressed: () => _baixarPdf(quote),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 19),
                  label: const Text('Baixar / Imprimir Proposta (.PDF)'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ],

        // 6. RODAPÉ WHITE-LABEL DO SEU ESTÚDIO (REDES SOCIAIS CLICÁVEIS)
        if (socials.isNotEmpty && !isClosed) ...[
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: socials.map((s) {
              return InkWell(
                onTap: () => _abrirCanalSocial(s),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: context.appCardBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: context.appBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_iconForSocial(s['key'] ?? ''), size: 15, color: context.appPrimary),
                      const SizedBox(width: 6),
                      Text(
                        s['handle'] ?? '',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.appTextPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          'Proposta comercial emitida por $companyName',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
        ),
      ],
    );
  }
}

class _ClientDecisionDialog extends StatefulWidget {
  final bool approved;
  final String initialName;
  final bool isBuyMode;
  final bool hasPaymentOptions;

  const _ClientDecisionDialog({
    required this.approved,
    required this.initialName,
    this.isBuyMode = false,
    this.hasPaymentOptions = false,
  });

  @override
  State<_ClientDecisionDialog> createState() => _ClientDecisionDialogState();
}

class _ClientDecisionDialogState extends State<_ClientDecisionDialog> {
  late final TextEditingController _nameCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  String? _selectedReason;

  static const _rejectReasons = [
    'Preço acima do esperado',
    'Preciso de prazo menor',
    'Quero alterar cor ou tamanho',
    'Apenas pesquisando no momento',
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final approved = widget.approved;
    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (approved ? AppColors.success : AppColors.danger).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              approved ? Icons.check_circle_rounded : Icons.cancel_outlined,
              color: approved ? AppColors.success : AppColors.danger,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              approved
                  ? (widget.isBuyMode ? 'Confirmar Compra?' : 'Aprovar Orçamento?')
                  : 'Recusar / Pedir Ajuste?',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              approved
                  ? (widget.isBuyMode
                      ? 'Ao confirmar, sua compra entra como reservada e as opções de pagamento (Pix / Cartão) serão exibidas na tela. A entrega é liberada após a confirmação do pagamento pelo estúdio.'
                      : 'Ao confirmar, o estúdio receberá sua aprovação automaticamente no sistema para dar andamento ao pedido.')
                  : 'Informe se deseja algum ajuste ou o motivo da recusa (opcional). O estúdio será atualizado automaticamente.',
              style: TextStyle(fontSize: 12.5, color: context.appTextSecondary, height: 1.4),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('input_client_decision_name'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Seu nome (opcional)',
                hintText: 'Ex: Maria Silva',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            if (!approved) ...[
              const SizedBox(height: 12),
              const Text(
                'Motivo rápido:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _rejectReasons.map((r) {
                  final active = _selectedReason == r;
                  return ChoiceChip(
                    label: Text(r, style: const TextStyle(fontSize: 11.5)),
                    selected: active,
                    onSelected: (v) {
                      setState(() {
                        _selectedReason = v ? r : null;
                        if (v && _noteCtrl.text.trim().isEmpty) {
                          _noteCtrl.text = r;
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('input_client_decision_note'),
              controller: _noteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: approved ? 'Observação (opcional)' : 'Comentário / sugestão (opcional)',
                hintText: approved
                    ? 'Ex: Pode produzir na cor preta, retiro na sexta.'
                    : 'Ex: Se conseguir fazer em 2 dias, fechamos!',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
        ElevatedButton.icon(
          key: const Key('btn_confirmar_decisao_cliente'),
          onPressed: () {
            final finalName = _nameCtrl.text.trim();
            final finalNote = _noteCtrl.text.trim().isNotEmpty
                ? _noteCtrl.text.trim()
                : (_selectedReason ?? '');
            Navigator.pop(context, (name: finalName, note: finalNote));
          },
          icon: Icon(approved ? Icons.check_rounded : Icons.send_rounded, size: 18),
          label: Text(
            approved
                ? (widget.isBuyMode
                    ? (widget.hasPaymentOptions ? 'Confirmar e Ver Pagamento' : 'Confirmar Compra')
                    : 'Confirmar Aprovação')
                : 'Confirmar Recusa',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: approved ? AppColors.successDark : AppColors.dangerDark,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _SpecTileData {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? subValue;

  const _SpecTileData({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.subValue,
  });
}

class _SpecBentoTile extends StatelessWidget {
  final _SpecTileData item;

  const _SpecBentoTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appCardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: context.appTint(item.color),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(item.icon, size: 18, color: item.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: context.appTextSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.value,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary,
                  ),
                ),
                if (item.subValue != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.subValue!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.appPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
