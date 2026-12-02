import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import 'background_removal.dart';
import 'svg_model.dart';
import 'vectorize.dart';

/// A 24-bit BMP containing the exact foreground mask used by pixel tracing.
Uint8List maskBitmap(PreparedRaster raster) {
  final rgb = Uint8List(raster.width * raster.height * 3);
  for (var i = 0; i < raster.foreground.length; i++) {
    final color = raster.foreground[i] == 1 ? 0 : 255;
    rgb[i * 3] = rgb[i * 3 + 1] = rgb[i * 3 + 2] = color;
  }
  return _bitmap(raster.width, raster.height, rgb);
}

Uint8List _bitmap(int width, int height, Uint8List rgb) {
  final stride = (width * 3 + 3) & ~3;
  final data = Uint8List(54 + stride * height);
  final header = ByteData.sublistView(data);
  data[0] = 0x42;
  data[1] = 0x4d;
  header.setUint32(2, data.length, Endian.little);
  header.setUint32(10, 54, Endian.little);
  header.setUint32(14, 40, Endian.little);
  header.setInt32(18, width, Endian.little);
  header.setInt32(22, height, Endian.little);
  header.setUint16(26, 1, Endian.little);
  header.setUint16(28, 24, Endian.little);
  header.setUint32(34, stride * height, Endian.little);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final source = (y * width + x) * 3;
      final i = 54 + (height - 1 - y) * stride + x * 3;
      data[i] = rgb[source + 2];
      data[i + 1] = rgb[source + 1];
      data[i + 2] = rgb[source];
    }
  }
  return data;
}

/// Runs the bundled Windows x64 tracer on a preprocessed, local mask.
Future<SvgDocumentModel> traceCurves(
  PreparedRaster raster, {
  required double tolerance,
  required int minArea,
  String? executable,
}) => _trace(
  maskBitmap(filterSmallComponents(raster, minArea)),
  raster.width,
  raster.height,
  tolerance: tolerance,
  minArea: 0,
  executable: executable,
);

Future<SvgDocumentModel> traceColors(
  PreparedColorRaster raster, {
  required double tolerance,
  required int minArea,
  required int colorCount,
  List<String> palette = const [],
  String? executable,
}) async {
  if (colorCount < 2 ||
      colorCount > 16 ||
      palette.any((color) => !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)) ||
      (palette.isNotEmpty && (palette.length < 2 || palette.length > 16))) {
    throw const FormatException('Bitte 2 bis 16 Farben als #RRGGBB eingeben.');
  }
  Uint8List image;
  if (raster.alpha != null) {
    final rgba = Uint8List(raster.width * raster.height * 4);
    for (var i = 0; i < raster.width * raster.height; i++) {
      rgba.setRange(i * 4, i * 4 + 3, raster.rgb, i * 3);
      rgba[i * 4 + 3] = raster.alpha![i];
    }
    image = await encodeRgbaPng(rgba, raster.width, raster.height);
  } else {
    image = _bitmap(raster.width, raster.height, raster.rgb);
  }
  return _trace(
    image,
    raster.width,
    raster.height,
    tolerance: tolerance,
    minArea: minArea,
    executable: executable,
    colorCount: colorCount,
    palette: palette,
    png: raster.alpha != null,
  );
}

Future<SvgDocumentModel> _trace(
  Uint8List bitmap,
  int width,
  int height, {
  required double tolerance,
  required int minArea,
  String? executable,
  int? colorCount,
  List<String> palette = const [],
  bool png = false,
}) async {
  if (!Platform.isWindows)
    throw UnsupportedError(
      'Kurvenanpassung ist derzeit nur unter Windows verfügbar.',
    );
  final dir = await Directory.systemTemp.createTemp('svgbuilder_trace_');
  try {
    final input = File(
      '${dir.path}${Platform.pathSeparator}input.${png ? 'png' : 'bmp'}',
    );
    final output = File('${dir.path}${Platform.pathSeparator}output.svg');
    await input.writeAsBytes(bitmap);
    final String command;
    if (executable != null) {
      command = executable;
    } else {
      final bytes = await rootBundle.load('windows/vtracer.exe');
      final file = File('${dir.path}${Platform.pathSeparator}vtracer.exe');
      await file.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
      command = file.path;
    }
    final process = await Process.start(command, [
      '--input',
      input.path,
      '--output',
      output.path,
      if (colorCount == null) ...[
        '--preset',
        'bw',
      ] else ...[
        '--clustering',
        'color-cluster',
        '--hierarchical',
        'cutout',
        if (palette.isEmpty) ...[
          '--max-colors',
          '$colorCount',
        ] else ...[
          '--palette',
          palette.join(','),
        ],
      ],
      '--mode',
      'spline',
      '--filter-speckle',
      minArea.clamp(0, 128).toString(),
      '--simplify',
      tolerance.clamp(.1, 4).toString(),
      '--path-precision',
      '4',
    ]);
    // Drain both streams before waiting to avoid a full pipe stalling the process.
    final stdoutFuture = process.stdout
        .transform(const SystemEncoding().decoder)
        .join();
    final stderrFuture = process.stderr
        .transform(const SystemEncoding().decoder)
        .join();
    final int code;
    try {
      code = await process.exitCode.timeout(const Duration(seconds: 60));
    } on Exception {
      process.kill();
      await process.exitCode;
      rethrow;
    }
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (code != 0 || !await output.exists())
      throw StateError(
        'Kurvenanpassung fehlgeschlagen: ${stderr.trim().isNotEmpty ? stderr.trim() : stdout.trim()}',
      );
    final xml = XmlDocument.parse(await output.readAsString());
    final root = xml.rootElement;
    root.setAttribute('width', '100mm');
    root.setAttribute('height', '${100 * height / width}mm');
    root.setAttribute('viewBox', '0 0 $width $height');
    final model = parseSvg(xml.toXmlString(), 96);
    for (final object in model.objects) {
      object.operation = Operation.line;
    }
    return model;
  } finally {
    await dir.delete(recursive: true);
  }
}
