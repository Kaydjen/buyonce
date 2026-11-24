import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/utils/result.dart';
import '../../domain/models/product.dart';
import '../../l10n/l10n.dart';
import '../view_models/groups/groups_view_model.dart';
import '../view_models/list/list_view_model.dart';
import '../widgets/toast.dart';

/// The large photo of a product: pinch to zoom; the camera replaces it, the bin removes
/// it (and closes the screen).
class ProductPhotoScreen extends ConsumerStatefulWidget {
  const ProductPhotoScreen({super.key, required this.product});

  final Product product;

  @override
  ConsumerState<ProductPhotoScreen> createState() => _ProductPhotoScreenState();
}

class _ProductPhotoScreenState extends ConsumerState<ProductPhotoScreen> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await ref
        .read(listRepositoryProvider)
        .getPhoto(widget.product.id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _bytes = switch (result) {
        Ok(:final value) => value,
        Failure() => null,
      };
    });
  }

  Future<void> _change() async {
    final outcome = await ref
        .read(listViewModelProvider.notifier)
        .takeProductPhoto(widget.product);
    if (!mounted) return;
    switch (outcome) {
      case PhotoOutcome.saved:
        setState(() => _loading = true);
        await _load();
      case PhotoOutcome.failed:
        showToast(context, context.l10n.couldntSavePhoto);
      case PhotoOutcome.cancelled:
        break;
    }
  }

  Future<void> _remove() async {
    await ref
        .read(listViewModelProvider.notifier)
        .removeProductPhoto(widget.product);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final broken = Center(
      child: Icon(Icons.broken_image_outlined, color: t.muted, size: 48),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.product.name, maxLines: 1),
        actions: [
          IconButton(
            key: const Key('photoChange'),
            tooltip: context.l10n.photoTooltip,
            icon: const Icon(Icons.photo_camera_outlined),
            onPressed: _change,
          ),
          IconButton(
            key: const Key('photoRemove'),
            tooltip: context.l10n.delete,
            icon: const Icon(Icons.delete_outline),
            onPressed: _remove,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _bytes == null
          ? broken
          : InteractiveViewer(
              key: const Key('productPhoto'),
              minScale: 1,
              maxScale: 6,
              child: Center(
                child: Image.memory(
                  _bytes!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => broken,
                ),
              ),
            ),
    );
  }
}
