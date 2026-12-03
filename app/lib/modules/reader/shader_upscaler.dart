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
  int _loadGeneration = 0;

  bool get _needsShader =>
      widget.upscalerQuality != UpscalerQuality.off || widget.warmNightFilter > 0.01;

  bool get _needsCustomDecode => _needsShader || widget.autoCropBorders;

  @override
  void initState() {
    super.initState();
    if (_needsCustomDecode) {
      _loadAssets();
    }
  }

  @override
  void didUpdateWidget(covariant ShaderUpscaledPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pathChanged = oldWidget.localFilePath != widget.localFilePath;
    final cropChanged = oldWidget.autoCropBorders != widget.autoCropBorders;
    final becameCustom = _needsCustomDecode && _decodedImage == null;
    if (pathChanged || cropChanged || becameCustom) {
      if (_needsCustomDecode) {
        _loadAssets();
      } else {
        _loadGeneration++;
        _decodedImage?.dispose();
        _decodedImage = null;
        _cropRect = null;
      }
    }
  }

  Future<void> _loadAssets() async {
    final generation = ++_loadGeneration;
    final program = _needsShader ? await ShaderUpscaledPageImage.loadProgram() : _program;
    final file = File(widget.localFilePath);
    if (!await file.exists()) return;

    ui.Codec? codec;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted || generation != _loadGeneration) return;
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      Rect? crop;
      if (widget.autoCropBorders) {
        crop = await _detectBorderCropRect(image);
      }
      if (!mounted || generation != _loadGeneration) {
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
    } finally {
      codec?.dispose();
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
      return Rect.fromLTRB(left.toDouble(), top.toDouble(), (right + 1).toDouble(), (bottom + 1).toDouble());
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _decodedImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _decodedImage;
    final program = _program;
    final useShader = image != null && program != null && _needsShader;
    final useCroppedCanvas = image != null && !useShader && widget.autoCropBorders && _cropRect != null;

    if (!useShader && !useCroppedCanvas) {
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

    // RepaintBoundary isolates FlutterFragCoord().xy origin to (0, 0) per page inside ListView.
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: CustomPaint(
          painter: useShader
              ? _FragmentUpscalePainter(
                  image: image,
                  program: program,
                  strength: widget.upscalerQuality.shaderStrength,
                  warmth: widget.warmNightFilter,
                  srcRect: srcRect,
                )
              : _CroppedImagePainter(image: image, srcRect: srcRect),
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
    final imgW = image.width.toDouble().clamp(1.0, double.infinity);
    final imgH = image.height.toDouble().clamp(1.0, double.infinity);
    final normLeft = (srcRect.left / imgW).clamp(0.0, 1.0);
    final normTop = (srcRect.top / imgH).clamp(0.0, 1.0);
    final normWidth = (srcRect.width / imgW).clamp(0.001, 1.0 - normLeft);
    final normHeight = (srcRect.height / imgH).clamp(0.001, 1.0 - normTop);

    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, strength)
      ..setFloat(3, warmth)
      ..setFloat(4, normLeft)
      ..setFloat(5, normTop)
      ..setFloat(6, normWidth)
      ..setFloat(7, normHeight)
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

class _CroppedImagePainter extends CustomPainter {
  const _CroppedImagePainter({
    required this.image,
    required this.srcRect,
  });

  final ui.Image image;
  final Rect srcRect;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      srcRect,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(covariant _CroppedImagePainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.srcRect != srcRect;
}
