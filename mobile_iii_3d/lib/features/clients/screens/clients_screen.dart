import 'package:flutter/material.dart';
import '../../../database/db_helper.dart';
import '../../../widgets/app_ui.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  List<Map<String, dynamic>> _clientes = [];
  String _busca = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _carregarClientes();
  }

  Future<void> _carregarClientes() async {
    setState(() => _isLoading = true);
    final list = await DbHelper.getAll('clientes');
    if (mounted) {
      setState(() {
        _clientes = list;
        _isLoading = false;
      });
    }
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
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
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
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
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
