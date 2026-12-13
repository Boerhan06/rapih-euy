import 'dart:io';
import 'package:flutter/material.dart';
import '../models/engine_models.dart';
import '../services/rust_engine_service.dart';
import '../theme/app_theme.dart';

Widget buildMediaThumbnail(ScannedFile file, double size, Widget fallback) {
  final Widget thumbContent;
  if (file.isImage && File(file.path).existsSync()) {
    thumbContent = Image.file(
      File(file.path),
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  } else {
    thumbContent = Image.network(
      RustEngineService().thumbUrl(file.path),
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

  return ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          thumbContent,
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
  if (file.isImage && File(file.path).existsSync()) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 280),
        width: double.infinity,
        color: AppTheme.surfaceOatmeal,
        child: Image.file(
          File(file.path),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }

  return ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: Container(
      height: 240,
      width: double.infinity,
      color: AppTheme.charcoal,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            RustEngineService().thumbUrl(file.path),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => fallback,
          ),
          Center(
            child: InkWell(
              onTap: onOpenExternal,
              borderRadius: BorderRadius.circular(32),
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
