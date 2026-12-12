import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/image_paste_service.dart';
import 'app_ui.dart';

/// Exibe um menu inferior limpo para escolher entre Câmera e Galeria (e opcionalmente Colar).
Future<String?> showPhotoSourceChooser(
  BuildContext context, {
  String title = 'Adicionar Foto',
  bool showPasteOption = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                title,
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              key: const Key('opt_foto_camera'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              tileColor: ctx.appSurfaceAlt,
              leading: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: ctx.appTint(AppColors.primary),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.photo_camera_rounded, color: AppColors.primary, size: 22),
              ),
              title: const Text('Câmera', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Tirar foto agora com a câmera', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(ctx, 'CAMERA'),
            ),
            const SizedBox(height: 8),
            ListTile(
              key: const Key('opt_foto_galeria'),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              tileColor: ctx.appSurfaceAlt,
              leading: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: ctx.appTint(AppColors.cyan),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.photo_library_rounded, color: AppColors.cyan, size: 22),
              ),
              title: const Text('Galeria / Arquivos', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Escolher uma foto salva no dispositivo', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(ctx, 'GALLERY'),
            ),
            if (showPasteOption) ...[
              const SizedBox(height: 8),
              ListTile(
                key: const Key('opt_foto_colar'),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                tileColor: ctx.appSurfaceAlt,
                leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: ctx.appTint(AppColors.success),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.content_paste_rounded, color: AppColors.success, size: 22),
                ),
                title: const Text('Colar (Ctrl+V)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Usar imagem copiada na área de transferência', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(ctx, 'PASTE'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Card reutilizável para exibir, ampliar, colar (`Ctrl+V`), tirar foto pela câmera ou escolher da galeria.
class ProjectPhotoPickerCard extends StatefulWidget {
  final Uint8List? imageBytes;
  final ValueChanged<Uint8List?> onChanged;
  final String title;
  final String subtitle;
  final bool enableGlobalPasteShortcut;
  final bool compact;

  const ProjectPhotoPickerCard({
    super.key,
    required this.imageBytes,
    required this.onChanged,
    this.title = 'Foto da Peça / Impressão',
    this.subtitle = 'Toque no ícone de foto para escolher Câmera ou Galeria, ou dê Ctrl+V. Sai no Catálogo, .PDF e Link.',
    this.enableGlobalPasteShortcut = true,
    this.compact = false,
  });

  @override
  State<ProjectPhotoPickerCard> createState() => _ProjectPhotoPickerCardState();
}

class _ProjectPhotoPickerCardState extends State<ProjectPhotoPickerCard> {
  VoidCallback? _disposePaste;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    if (widget.enableGlobalPasteShortcut) {
      _disposePaste = ImagePasteService.addPasteListener(_handlePastedBytes);
    }
  }

  @override
  void dispose() {
    _disposePaste?.call();
    super.dispose();
  }

  void _handlePastedBytes(Uint8List bytes) {
    if (!mounted) return;
    widget.onChanged(bytes);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Foto colada com sucesso! Ela aparecerá no Catálogo, .PDF e Link do orçamento.'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _colarFoto() async {
    setState(() => _isBusy = true);
    try {
      final bytes = await ImagePasteService.pasteImageFromClipboard();
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        _handlePastedBytes(bytes);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Nenhuma imagem detectada na área de transferência. Copie uma foto/print e aperte Ctrl+V ou use "Galeria / Arquivo".',
            ),
            backgroundColor: AppColors.warningDark,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _abrirSeletorOrigemFoto() async {
    final choice = await showPhotoSourceChooser(
      context,
      title: 'Escolher Foto da Peça',
    );
    if (choice == null || !mounted) return;
    if (choice == 'CAMERA') {
      await _capturarCamera();
    } else if (choice == 'GALLERY') {
      await _escolherGaleria();
    }
  }

  Future<void> _capturarCamera() async {
    setState(() => _isBusy = true);
    try {
      final bytes = await ImagePasteService.captureImageFromCamera();
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        widget.onChanged(bytes);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Foto capturada com sucesso!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _escolherGaleria() async {
    setState(() => _isBusy = true);
    try {
      final bytes = await ImagePasteService.pickImageFromGallery();
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        widget.onChanged(bytes);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Foto da peça adicionada com sucesso!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _abrirZoom(BuildContext context, Uint8List bytes) {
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
                constraints: const BoxConstraints(maxWidth: 680, maxHeight: 560),
                child: InteractiveViewer(
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: IconButton(
                      tooltip: 'Trocar foto (Câmera / Galeria)',
                      icon: const Icon(Icons.add_a_photo_outlined, color: Colors.white, size: 19),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _abrirSeletorOrigemFoto();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = widget.imageBytes;
    final hasImage = bytes != null && bytes.isNotEmpty;
    final thumbSize = widget.compact ? 64.0 : 80.0;

    return Container(
      key: const Key('card_project_photo_picker'),
      padding: EdgeInsets.all(widget.compact ? 11 : 13),
      decoration: BoxDecoration(
        color: context.appSurfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasImage
              ? context.appTintBorder(AppColors.cyan, lightAlpha: 0.45, darkAlpha: 0.55)
              : context.appBorder,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          InkWell(
            key: const Key('btn_icone_foto_picker'),
            onTap: _isBusy
                ? null
                : (hasImage ? () => _abrirZoom(context, bytes) : _abrirSeletorOrigemFoto),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: thumbSize,
              height: thumbSize,
              decoration: BoxDecoration(
                color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.appBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasImage
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(bytes, fit: BoxFit.cover),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(Icons.zoom_in_rounded, color: Colors.white, size: 13),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined, size: 22, color: context.appPrimary),
                        const SizedBox(height: 3),
                        Text(
                          'Foto',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: context.appTextSecondary,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.title,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (hasImage) ...[
                      const SizedBox(width: 6),
                      const AppStatusBadge(label: 'Pronta', color: AppColors.success, compact: true),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  widget.subtitle,
                  style: TextStyle(fontSize: 11.5, color: context.appTextSecondary, height: 1.3),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('btn_colar_foto'),
                      onPressed: _isBusy ? null : _colarFoto,
                      icon: const Icon(Icons.content_paste_rounded, size: 15),
                      label: const Text('Colar (Ctrl+V)', style: TextStyle(fontSize: 11.5)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('btn_escolher_foto'),
                      onPressed: _isBusy ? null : _abrirSeletorOrigemFoto,
                      icon: const Icon(Icons.add_a_photo_outlined, size: 15),
                      label: const Text('Câmera / Galeria', style: TextStyle(fontSize: 11.5)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    if (hasImage)
                      TextButton.icon(
                        key: const Key('btn_remover_foto'),
                        onPressed: _isBusy ? null : () => widget.onChanged(null),
                        icon: const Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.danger),
                        label: const Text(
                          'Remover',
                          style: TextStyle(fontSize: 11.5, color: AppColors.danger),
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
