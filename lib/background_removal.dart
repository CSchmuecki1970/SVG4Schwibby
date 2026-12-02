import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

const _size = 320;

/// U²-Net's RGB normalization, in channel-first layout.
Float32List modelInput(Uint8List rgba) {
  if (rgba.length != _size * _size * 4)
    throw ArgumentError('Invalid input size');
  var maximum = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      maximum = math.max(maximum, rgba[i + c]);
    }
  }
  final scale = math.max(1, maximum);
  const mean = [.485, .456, .406], std = [.229, .224, .225];
  final result = Float32List(_size * _size * 3);
  for (var i = 0; i < _size * _size; i++) {
    for (var c = 0; c < 3; c++) {
      result[c * _size * _size + i] =
          (rgba[i * 4 + c] / scale - mean[c]) / std[c];
    }
  }
  return result;
}

/// Resamples the model's normalized soft mask and applies a configurable cutoff.
Uint8List applyForegroundMask(
  Uint8List source,
  int width,
  int height,
  List<double> prediction,
  double cutoff,
) {
  if (source.length != width * height * 4 || prediction.length != _size * _size)
    throw ArgumentError('Invalid mask dimensions');
  var low = double.infinity, high = double.negativeInfinity;
  for (final v in prediction) {
    if (!v.isFinite) throw StateError('Ungültige Modellantwort.');
    low = math.min(low, v);
    high = math.max(high, v);
  }
  if (high - low < 1e-8)
    throw StateError('Das Modell konnte kein Motiv erkennen.');
  final output = Uint8List.fromList(source);
  for (var y = 0; y < height; y++) {
    final fy = ((y + .5) * _size / height - .5).clamp(0.0, _size - 1.0);
    final y0 = fy.floor(), y1 = math.min(y0 + 1, _size - 1), dy = fy - y0;
    for (var x = 0; x < width; x++) {
      final fx = ((x + .5) * _size / width - .5).clamp(0.0, _size - 1.0);
      final x0 = fx.floor(), x1 = math.min(x0 + 1, _size - 1), dx = fx - x0;
      final a =
          prediction[y0 * _size + x0] * (1 - dx) +
          prediction[y0 * _size + x1] * dx;
      final b =
          prediction[y1 * _size + x0] * (1 - dx) +
          prediction[y1 * _size + x1] * dx;
      if (((a * (1 - dy) + b * dy) - low) / (high - low) < cutoff)
        output[(y * width + x) * 4 + 3] = 0;
    }
  }
  return output;
}

Future<Uint8List> encodeRgbaPng(Uint8List rgba, int width, int height) async {
  // Flutter raw RGBA expects premultiplied color channels.
  final premultiplied = Uint8List.fromList(rgba);
  for (var i = 0; i < premultiplied.length; i += 4) {
    final alpha = premultiplied[i + 3];
    for (var c = 0; c < 3; c++) {
      premultiplied[i + c] = (premultiplied[i + c] * alpha / 255).round();
    }
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(premultiplied);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  try {
    final codec = await descriptor.instantiateCodec();
    try {
      final frame = await codec.getNextFrame();
      try {
        return (await frame.image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

Future<List<double>> detectForeground(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: _size,
    targetHeight: _size,
    allowUpscaling: true,
  );
  final frame = await codec.getNextFrame();
  late final Uint8List pixels;
  try {
    pixels = (await frame.image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!.buffer.asUint8List();
  } finally {
    frame.image.dispose();
    codec.dispose();
  }
  final session = await OnnxRuntime().createSessionFromAsset(
    'assets/models/u2netp.onnx',
  );
  OrtValue? input;
  Map<String, OrtValue> outputs = {};
  try {
    input = await OrtValue.fromList(modelInput(pixels), [1, 3, _size, _size]);
    outputs = await session.run({session.inputNames.first: input});
    final values = await outputs[session.outputNames.first]!.asFlattenedList();
    if (values.length != _size * _size)
      throw StateError('Unerwartete Maskengröße.');
    return values.map((value) => (value as num).toDouble()).toList();
  } finally {
    await input?.dispose();
    for (final output in outputs.values) {
      await output.dispose();
    }
    await session.close();
  }
}
