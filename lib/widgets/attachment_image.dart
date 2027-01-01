import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/attachment_vault.dart';

/// Displays a local attachment, decrypting encrypted files in memory.
///
/// Remote URLs remain handled by [Image.network] at the call sites.
class AttachmentImage extends StatefulWidget {
  final String path;
  final BoxFit fit;
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;
  final AttachmentVault? vault;

  const AttachmentImage({
    super.key,
    required this.path,
    this.fit = BoxFit.cover,
    this.errorBuilder,
    this.vault,
  });

  @override
  State<AttachmentImage> createState() => _AttachmentImageState();
}

class _AttachmentImageState extends State<AttachmentImage> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AttachmentImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.vault != widget.vault) {
      _load();
    }
  }

  void _load() {
    _bytes = (widget.vault ?? AttachmentVault.shared).readBytes(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return widget.errorBuilder?.call(
                context,
                snapshot.error!,
                snapshot.stackTrace,
              ) ??
              const SizedBox.shrink();
        }
        final bytes = snapshot.data;
        if (bytes == null) return const SizedBox.expand();
        return Image.memory(
          bytes,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) =>
              widget.errorBuilder?.call(context, error, stackTrace) ??
              const SizedBox.shrink(),
        );
      },
    );
  }
}
