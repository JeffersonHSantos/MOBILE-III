import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _isExporting = false;
  bool _isImporting = false;
  String? _ultimoArquivoSalvo;
  String? _ultimoArquivoImportado;
  String? _ultimoResumoImportacao;

  Future<void> _exportarArquivoJson() async {
    setState(() => _isExporting = true);
    try {
      final jsonStr = await DbHelper.exportarBancoJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      final fileName = 'backup_3d_erp_$stamp.json';

      await FilePicker.saveFile(
        dialogTitle: 'Salvar Backup JSON',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );

      if (mounted) {
        setState(() {
          _isExporting = false;
          _ultimoArquivoSalvo = fileName;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup "$fileName" exportado com sucesso!'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao exportar backup: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _importarArquivoJson() async {
    setState(() => _isImporting = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );

      if (files.isEmpty) {
        if (mounted) setState(() => _isImporting = false);
        return;
      }

      final file = files.first;
      final bytes = await file.xFile.readAsBytes();
      final content = utf8.decode(bytes);
      final resumo = await DbHelper.importarBancoJson(content);
      final qtdOrc = resumo['vendas'] ?? 0;
      final qtdCaixa = resumo['movimentacoes_caixa'] ?? 0;
      final qtdFil = resumo['filamentos'] ?? 0;
      final qtdImp = resumo['impressoras'] ?? 0;
      final resumoTexto =
          '$qtdOrc orçamento(s) • $qtdCaixa caixa/payback • $qtdFil filamento(s) • $qtdImp impressora(s)';

      if (mounted) {
        setState(() {
          _isImporting = false;
          _ultimoArquivoImportado = file.name;
          _ultimoResumoImportacao = resumoTexto;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup "${file.name}" restaurado! $resumoTexto'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao importar arquivo JSON: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final infoBg = isDark ? const Color(0xFF131C31) : const Color(0xFFEEF2FF);
    final infoBorder = isDark ? const Color(0xFF334155) : const Color(0xFFC7D2FE);
    final infoTitle = isDark ? Colors.white : const Color(0xFF1E1B4B);
    final infoSub = isDark ? const Color(0xFF94A3B8) : const Color(0xFF4B5563);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup & Restauração (.JSON)'),
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: infoBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: infoBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_done_rounded, color: Color(0xFF22D3EE), size: 34),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Backup Completo em Arquivo .JSON',
                              style: TextStyle(fontWeight: FontWeight.bold, color: infoTitle),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Salve um arquivo .json com todo seu estoque, impressoras, clientes, produtos, orçamentos (pendentes, aprovados, recusados e cancelados), produção, caixa/payback, avarias e dados da empresa. Por segurança, login e senha nunca são salvos no backup.',
                              style: TextStyle(color: infoSub, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Card Exportar
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.download_rounded, color: Color(0xFF22D3EE)),
                            SizedBox(width: 8),
                            Text(
                              '1. Exportar Backup (.JSON)',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Gera e baixa um arquivo .json contendo todos os dados do aplicativo para guardar em segurança.',
                          style: TextStyle(color: infoSub, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _isExporting ? null : _exportarArquivoJson,
                          icon: const Icon(Icons.save_alt_rounded),
                          label: Text(_isExporting ? 'Salvando arquivo...' : 'Salvar Arquivo de Backup (.JSON)'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        if (_ultimoArquivoSalvo != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Último backup exportado: $_ultimoArquivoSalvo',
                            style: const TextStyle(color: Color(0xFF10B981), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Card Importar
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.upload_file_rounded, color: Color(0xFFA855F7)),
                            SizedBox(width: 8),
                            Text(
                              '2. Importar / Restaurar Backup (.JSON)',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Selecione um arquivo .json de backup salvo anteriormente para restaurar seus dados e estoque.',
                          style: TextStyle(color: infoSub, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _isImporting ? null : _importarArquivoJson,
                          icon: const Icon(Icons.folder_open_rounded),
                          label: Text(_isImporting ? 'Importando arquivo...' : 'Selecionar Arquivo .JSON para Importar'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        if (_ultimoArquivoImportado != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Último arquivo importado: $_ultimoArquivoImportado',
                            style: const TextStyle(color: Color(0xFF10B981), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          if (_ultimoResumoImportacao != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Restaurado: $_ultimoResumoImportacao (login preservado)',
                              style: TextStyle(color: infoSub, fontSize: 12),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
