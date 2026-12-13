import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;
import '../models/engine_models.dart';
import '../services/rust_engine_service.dart';
import '../theme/app_theme.dart';

Widget buildMediaThumbnail(ScannedFile file, double size, Widget fallback) {
  final thumbUrl = RustEngineService().thumbUrl(file.path);

  return ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            thumbUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback,
          ),
          if (file.isVideo)
            Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 15),
              ),
            ),
        ],
      ),
    ),
  );
}

Widget buildMediaFullPreview(
  ScannedFile file,
  VoidCallback onOpenExternal,
  Widget fallback,
) {
  final mediaUrl = RustEngineService().mediaUrl(file.path);

  if (file.isImage) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 280),
        width: double.infinity,
        color: AppTheme.surfaceOatmeal,
        child: Image.network(
          mediaUrl,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }

  return ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: Container(
      height: 250,
      width: double.infinity,
      color: AppTheme.charcoal,
      child: HtmlElementView.fromTagName(
        tagName: 'video',
        onElementCreated: (Object element) {
          final video = element as web.HTMLVideoElement;
          video.src = mediaUrl;
          video.controls = true;
          video.autoplay = true;
          video.muted = true;
          video.style
            ..width = '100%'
            ..height = '100%'
            ..objectFit = 'contain'
            ..backgroundColor = '#1E2024';
        },
      ),
    ),
  );
}
