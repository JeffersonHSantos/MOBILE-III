import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../widgets/app_ui.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _dateFormat = DateFormat('dd/MM/yyyy');
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _vendas = [];
  String _busca = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarClientes();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted) _carregarClientes();
  }

  Future<void> _carregarClientes() async {
    setState(() => _isLoading = true);
    final list = await DbHelper.getAll('clientes');
    final vendas = await DbHelper.getAll('vendas');
    if (mounted) {
      setState(() {
        _clientes = list;
        _vendas = vendas.reversed.toList();
        _isLoading = false;
      });
    }
  }

  List<Map<String, dynamic>> _vendasDoCliente(String? clienteId) {
    if (clienteId == null || clienteId.isEmpty) return const [];
    return _vendas.where((v) => v['clienteId']?.toString() == clienteId).toList();
  }

  double _totalGastoCliente(List<Map<String, dynamic>> vendasCliente) {
    double total = 0.0;
    for (final v in vendasCliente) {
      final st = OrderWorkflowService.statusOrcamento(v);
      final stPag = OrderWorkflowService.statusPagamento(v);
      if (st == 'APROVADO') {
        total += OrderWorkflowService.valorTotal(v);
      } else if (st == 'CANCELADO' && stPag != 'ESTORNADO') {
        total += OrderWorkflowService.valorJaPago(v);
      }
    }
    return total;
  }

  Future<void> _abrirWhatsAppCliente(Map<String, dynamic> cliente) async {
    final nome = (cliente['nome'] ?? 'Cliente').toString().trim();
    final rawPhone = (cliente['telefoneWhatsapp'] ?? '').toString();
    final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    final msg = Uri.encodeComponent(
      'Olá $nome! Tudo bem? Passando para saber se precisa de novas peças em impressão 3D ou alguma reposição.',
    );
    final targetPhone = digits.isEmpty
        ? ''
        : (digits.startsWith('55') ? digits : '55$digits');
    final uri = Uri.parse(
      targetPhone.isEmpty ? 'https://wa.me/?text=$msg' : 'https://wa.me/$targetPhone?text=$msg',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: uri.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Link do WhatsApp copiado para a área de transferência!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _abrirHistoricoCliente(Map<String, dynamic> cliente) async {
    final clienteId = cliente['id']?.toString();
    final nome = (cliente['nome'] ?? 'Cliente').toString();
    final telefone = (cliente['telefoneWhatsapp'] ?? '').toString().trim();
    final email = (cliente['email'] ?? '').toString().trim();
    final pedidos = _vendasDoCliente(clienteId);
    final totalGasto = _totalGastoCliente(pedidos);
    final aprovados = pedidos.where((v) => (v['statusOrcamento'] ?? '') == 'APROVADO').length;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          key: const Key('sheet_historico_cliente'),
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: context.appTint(AppColors.primary),
                      child: Text(
                        nome.isNotEmpty ? nome.substring(0, 1).toUpperCase() : 'C',
                        style: TextStyle(
                          color: context.appPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nome,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (telefone.isNotEmpty || email.isNotEmpty)
                            Text(
                              [telefone, email].where((s) => s.isNotEmpty).join(' • '),
                              style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _ClientKpiBox(
                        label: 'Orçamentos',
                        value: '${pedidos.length}',
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ClientKpiBox(
                        label: 'Fechados',
                        value: '$aprovados',
                        color: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ClientKpiBox(
                        label: 'Total Gasto',
                        value: _currencyFormat.format(totalGasto),
                        color: AppColors.success,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  key: const Key('btn_whatsapp_recompra_cliente'),
                  onPressed: () => _abrirWhatsAppCliente(cliente),
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('Chamar no WhatsApp (Recompra)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Histórico de Orçamentos e Pedidos',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: context.appTextPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: pedidos.isEmpty
                      ? const AppEmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'Nenhum pedido vinculado a este cliente.',
                          subtitle: 'Ao salvar um orçamento na Precificação, selecione este cliente para acompanhar o histórico.',
                        )
                      : ListView.builder(
                          controller: scrollCtrl,
                          itemCount: pedidos.length,
                          itemBuilder: (_, idx) {
                            final v = pedidos[idx];
                            final codigo = (v['codigoOrcamento'] ?? 'ORC').toString();
                            final status = OrderWorkflowService.statusOrcamento(v);
                            final statusPag = OrderWorkflowService.statusPagamento(v);
                            final valor = OrderWorkflowService.valorTotal(v);
                            final dt = DateTime.tryParse((v['dataCriacao'] ?? '').toString());
                            final obs = (v['observacoes'] ?? '').toString();
                            final statusColor = status == 'APROVADO'
                                ? AppColors.success
                                : (status == 'CANCELADO' || status == 'RECUSADO' || status == 'EXPIRADO'
                                    ? AppColors.danger
                                    : AppColors.warning);

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                dense: true,
                                title: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(codigo, style: const TextStyle(fontWeight: FontWeight.w800)),
                                    AppStatusBadge(label: status, color: statusColor, compact: true),
                                    if (status == 'APROVADO' || statusPag == 'ESTORNADO')
                                      AppStatusBadge(
                                        label: statusPag == 'PAGO'
                                            ? 'Pago'
                                            : statusPag == 'PARCIAL'
                                                ? 'Sinal'
                                                : statusPag == 'ESTORNADO'
                                                    ? 'Estornado'
                                                    : 'Aguard. Pag.',
                                        color: statusPag == 'PAGO'
                                            ? AppColors.successDark
                                            : statusPag == 'PARCIAL'
                                                ? AppColors.info
                                                : statusPag == 'ESTORNADO'
                                                    ? AppColors.danger
                                                    : AppColors.warningDark,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (dt != null)
                                      Text(
                                        _dateFormat.format(dt),
                                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                      ),
                                    if (obs.isNotEmpty)
                                      Text(
                                        obs,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                      ),
                                  ],
                                ),
                                trailing: Text(
                                  _currencyFormat.format(valor),
                                  style: tabularStyle(
                                    TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: context.appPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _abrirModalCliente([Map<String, dynamic>? cliente]) async {
    final isEdicao = cliente != null;
    final nomeCtrl = TextEditingController(text: cliente?['nome'] ?? '');
    final zapCtrl = TextEditingController(text: cliente?['telefoneWhatsapp'] ?? '');
    final emailCtrl = TextEditingController(text: cliente?['email'] ?? '');
    final cpfCtrl = TextEditingController(text: cliente?['cpfCnpj'] ?? '');
    final cepCtrl = TextEditingController(text: cliente?['cep'] ?? '');
    final enderecoCtrl = TextEditingController(text: cliente?['endereco'] ?? '');
    final numeroCtrl = TextEditingController(text: cliente?['numero'] ?? '');
    final cidadeCtrl = TextEditingController(text: cliente?['cidade'] ?? '');
    final estadoCtrl = TextEditingController(text: cliente?['estado'] ?? '');
    final obsCtrl = TextEditingController(text: cliente?['observacoes'] ?? '');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEdicao ? 'Editar Cliente' : 'Cadastrar Novo Cliente'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nomeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nome Completo / Empresa *',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: zapCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefone / WhatsApp',
                  hintText: '(54) 99999-9999',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'E-mail'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: cpfCtrl,
                      decoration: const InputDecoration(labelText: 'CPF / CNPJ'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: enderecoCtrl,
                      decoration: const InputDecoration(labelText: 'Endereço'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: numeroCtrl,
                      decoration: const InputDecoration(labelText: 'Nº'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: cidadeCtrl,
                      decoration: const InputDecoration(labelText: 'Cidade'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: estadoCtrl,
                      decoration: const InputDecoration(labelText: 'UF'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: cepCtrl,
                      decoration: const InputDecoration(labelText: 'CEP'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: obsCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Observações'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton.icon(
            onPressed: () async {
              if (nomeCtrl.text.trim().isEmpty) return;

              final data = {
                'nome': nomeCtrl.text.trim(),
                'telefoneWhatsapp': zapCtrl.text.trim(),
                'email': emailCtrl.text.trim(),
                'cpfCnpj': cpfCtrl.text.trim(),
                'cep': cepCtrl.text.trim(),
                'endereco': enderecoCtrl.text.trim(),
                'numero': numeroCtrl.text.trim(),
                'cidade': cidadeCtrl.text.trim(),
                'estado': estadoCtrl.text.trim(),
                'observacoes': obsCtrl.text.trim(),
              };

              if (isEdicao) {
                await DbHelper.update('clientes', data, cliente['id']);
              } else {
                await DbHelper.insert('clientes', data);
              }

              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _carregarClientes();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(isEdicao ? 'Cliente atualizado!' : 'Cliente "${data['nome']}" cadastrado!'),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            icon: const Icon(Icons.check),
            label: Text(isEdicao ? 'Salvar' : 'Cadastrar'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _excluirCliente(String id, String nome) async {
    final confirm = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Cliente?',
      message: 'Deseja remover "$nome" do cadastro?',
    );

    if (confirm) {
      await DbHelper.delete('clientes', id);
      await _carregarClientes();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _clientes.where((c) {
      if (_busca.isEmpty) return true;
      final q = _busca.toLowerCase();
      return (c['nome'] ?? '').toString().toLowerCase().contains(q) ||
          (c['telefoneWhatsapp'] ?? '').toString().toLowerCase().contains(q) ||
          (c['email'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cadastro de Clientes'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrirModalCliente(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Novo Cliente'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Buscar por nome, WhatsApp ou e-mail...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (val) => setState(() => _busca = val),
                  ),
                ),
                Expanded(
                  child: filtrados.isEmpty
                      ? const AppEmptyState(
                          icon: Icons.people_outline_rounded,
                          title: 'Nenhum cliente encontrado.',
                          subtitle: 'Cadastre seus clientes para vincular rapidamente aos orçamentos.',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: filtrados.length,
                          itemBuilder: (context, index) {
                            final c = filtrados[index];
                            final nome = (c['nome'] ?? 'C').toString();
                            final inicial = nome.isNotEmpty ? nome.substring(0, 1).toUpperCase() : 'C';
                            final pedidosCliente = _vendasDoCliente(c['id']?.toString());
                            final totalGasto = _totalGastoCliente(pedidosCliente);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                key: Key('tile_cliente_${c['id']}'),
                                onTap: () => _abrirHistoricoCliente(c),
                                leading: CircleAvatar(
                                  backgroundColor: context.appTint(AppColors.primary),
                                  child: Text(
                                    inicial,
                                    style: TextStyle(color: context.appPrimary, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                title: Text(nome, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if ((c['telefoneWhatsapp'] ?? '').toString().isNotEmpty)
                                      Text(
                                        'WhatsApp: ${c['telefoneWhatsapp']}',
                                        style: TextStyle(color: context.appTextSecondary),
                                      ),
                                    if ((c['cidade'] ?? '').toString().isNotEmpty)
                                      Text(
                                        '${c['cidade']} - ${c['estado'] ?? ''}',
                                        style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                                      ),
                                    if (pedidosCliente.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          '${pedidosCliente.length} pedido(s) • Total gasto: ${_currencyFormat.format(totalGasto)}',
                                          style: const TextStyle(
                                            color: AppColors.success,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Histórico de pedidos',
                                      icon: Icon(Icons.history_rounded, size: 20, color: context.appPrimary),
                                      onPressed: () => _abrirHistoricoCliente(c),
                                    ),
                                    IconButton(
                                      tooltip: 'Editar cliente',
                                      icon: Icon(Icons.edit_outlined, size: 20, color: context.appTextSecondary),
                                      onPressed: () => _abrirModalCliente(c),
                                    ),
                                    IconButton(
                                      tooltip: 'Excluir cliente',
                                      icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
                                      onPressed: () => _excluirCliente(c['id'], nome),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _ClientKpiBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _ClientKpiBox({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.appTint(color),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.appTintBorder(color)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: context.appTextSecondary, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: tabularStyle(
              TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: color),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
