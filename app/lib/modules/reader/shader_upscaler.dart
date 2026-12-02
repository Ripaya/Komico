import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../manager/models.dart';

/// Real-time GPU FragmentProgram image upscaler & warm night filter for local page files.
/// Strictly zero network calls — decodes local cached images provided by Fetcher.
class ShaderUpscaledPageImage extends StatefulWidget {
  const ShaderUpscaledPageImage({
    super.key,
    required this.localFilePath,
    required this.upscalerQuality,
    required this.warmNightFilter,
    required this.autoCropBorders,
    this.fit = BoxFit.contain,
  });

  final String localFilePath;
  final UpscalerQuality upscalerQuality;
  final double warmNightFilter;
  final bool autoCropBorders;
  final BoxFit fit;

  static Future<ui.FragmentProgram?>? _programFuture;

  static Future<ui.FragmentProgram?> loadProgram() {
    _programFuture ??= ui.FragmentProgram.fromAsset('shaders/komico_upscale.frag')
        .then<ui.FragmentProgram?>((p) => p)
        .catchError((_) => null);
    return _programFuture!;
  }

  @override
  State<ShaderUpscaledPageImage> createState() => _ShaderUpscaledPageImageState();
}

class _ShaderUpscaledPageImageState extends State<ShaderUpscaledPageImage> {
  ui.Image? _decodedImage;
  ui.FragmentProgram? _program;
  Rect? _cropRect;

  @override
  void initState() {
    super.initState();
    _loadAssets();
  }

  @override
  void didUpdateWidget(covariant ShaderUpscaledPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.localFilePath != widget.localFilePath ||
        oldWidget.autoCropBorders != widget.autoCropBorders) {
      _loadAssets();
    }
  }

  Future<void> _loadAssets() async {
    final program = await ShaderUpscaledPageImage.loadProgram();
    final file = File(widget.localFilePath);
    if (!await file.exists()) return;

    try {
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      Rect? crop;
      if (widget.autoCropBorders) {
        crop = await _detectBorderCropRect(image);
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      _decodedImage?.dispose();
      setState(() {
        _program = program;
        _decodedImage = image;
        _cropRect = crop;
      });
    } catch (_) {
      // Fallback to standard Image.file rendering if decode fails.
    }
  }

  /// Automatic white/black border detection sampling perimeter scanlines.
  Future<Rect?> _detectBorderCropRect(ui.Image image) async {
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) return null;
      final w = image.width;
      final h = image.height;
      if (w < 32 || h < 32) return null;

      bool isUniformBorder(int r, int g, int b) {
        final isWhite = r > 242 && g > 242 && b > 242;
        final isBlack = r < 14 && g < 14 && b < 14;
        return isWhite || isBlack;
      }

      bool rowIsBorder(int y) {
        final step = (w ~/ 24).clamp(1, w);
        for (var x = 0; x < w; x += step) {
          final idx = (y * w + x) * 4;
          if (!isUniformBorder(
            byteData.getUint8(idx),
            byteData.getUint8(idx + 1),
            byteData.getUint8(idx + 2),
          )) {
            return false;
          }
        }
        return true;
      }

      bool colIsBorder(int x) {
        final step = (h ~/ 24).clamp(1, h);
        for (var y = 0; y < h; y += step) {
          final idx = (y * w + x) * 4;
          if (!isUniformBorder(
            byteData.getUint8(idx),
            byteData.getUint8(idx + 1),
            byteData.getUint8(idx + 2),
          )) {
            return false;
          }
        }
        return true;
      }

      final maxTrimX = (w * 0.14).round();
      final maxTrimY = (h * 0.14).round();

      var left = 0;
      while (left < maxTrimX && colIsBorder(left)) {
        left++;
      }
      var right = w - 1;
      while (right > w - 1 - maxTrimX && colIsBorder(right)) {
        right--;
      }
      var top = 0;
      while (top < maxTrimY && rowIsBorder(top)) {
        top++;
      }
      var bottom = h - 1;
      while (bottom > h - 1 - maxTrimY && rowIsBorder(bottom)) {
        bottom--;
      }

      if (right - left < w * 0.6 || bottom - top < h * 0.6) return null;
      return Rect.fromLTRB(left.toDouble(), top.toDouble(), right.toDouble(), bottom.toDouble());
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _decodedImage;
    final program = _program;
    final useShader = image != null &&
        program != null &&
        (widget.upscalerQuality != UpscalerQuality.off || widget.warmNightFilter > 0.01);

    if (!useShader) {
      return Image.file(
        File(widget.localFilePath),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
      );
    }

    final srcRect = _cropRect ??
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final aspectRatio = srcRect.width / srcRect.height;

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: CustomPaint(
        painter: _FragmentUpscalePainter(
          image: image,
          program: program,
          strength: widget.upscalerQuality.shaderStrength,
          warmth: widget.warmNightFilter,
          srcRect: srcRect,
        ),
      ),
    );
  }
}

class _FragmentUpscalePainter extends CustomPainter {
  const _FragmentUpscalePainter({
    required this.image,
    required this.program,
    required this.strength,
    required this.warmth,
    required this.srcRect,
  });

  final ui.Image image;
  final ui.FragmentProgram program;
  final double strength;
  final double warmth;
  final Rect srcRect;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, strength)
      ..setFloat(3, warmth)
      ..setImageSampler(0, image);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FragmentUpscalePainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.strength != strength ||
      oldDelegate.warmth != warmth ||
      oldDelegate.srcRect != srcRect;
}
