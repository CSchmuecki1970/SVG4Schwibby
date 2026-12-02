import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart' as drop;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'svg_model.dart';
import 'geometry_check.dart';
import 'image_preparation.dart';
import 'svg_region_split.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SVG → LightBurn',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315f69)),
      scaffoldBackgroundColor: const Color(0xfff3f5f4),
    ),
    home: const Home(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  SvgDocumentModel? model;
  String? imagePath;
  Uint8List? vectorReference;
  bool showOutlinesOnImage = false;
  bool selectIndividualRegions = true;
  bool splittingRegion = false;
  final Map<SvgObject, Operation> removedOperations = {};
  String? filename, source;
  double dpi = 96;
  bool dragging = false;
  final calibration = TextEditingController();
  String dimension = 'Breite';
  @override
  void dispose() {
    calibration.dispose();
    super.dispose();
  }

  Future<void> openPath(String path) async {
    try {
      final extension = path.split('.').last.toLowerCase();
      if (['png', 'jpg', 'jpeg'].contains(extension)) {
        final bytes = await File(path).readAsBytes();
        await validateImage(bytes);
        if (!mounted) return;
        setState(() {
          imagePath = path;
          model = null;
          vectorReference = null;
          showOutlinesOnImage = false;
          splittingRegion = false;
          removedOperations.clear();
          source = null;
          filename = path.split(Platform.pathSeparator).last;
        });
        return;
      }
      if (extension != 'svg') {
        throw const FormatException(
          'Bitte eine JPG-, PNG- oder SVG-Datei auswählen.',
        );
      }
      final s = await File(path).readAsString();
      final parsed = parseSvg(s, dpi);
      parsed.showSourceColors = true;
      setState(() {
        imagePath = null;
        source = s;
        model = parsed;
        vectorReference = null;
        showOutlinesOnImage = false;
        splittingRegion = false;
        removedOperations.clear();
        filename = path.split(Platform.pathSeparator).last;
      });
    } catch (e) {
      if (mounted) message('Import fehlgeschlagen: $e');
    }
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['svg', 'png', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path != null) await openPath(path);
  }

  Future<void> save() async {
    final m = model!;
    if (m.objects.every((o) => o.operation == Operation.ignore)) {
      message('Keine exportierbaren Objekte ausgewählt.');
      return;
    }
    final blocked = m.objects
        .where(
          (o) =>
              o.operation != Operation.ignore &&
              ((o.operation == Operation.fill && !o.closed) ||
                  (o.operation != Operation.fill &&
                      o.warning != null &&
                      !o.confirmed)),
        )
        .toList();
    if (blocked.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Export noch nicht möglich'),
          content: SingleChildScrollView(
            child: Text(
              [
                for (final o in blocked)
                  if (o.operation == Operation.fill && !o.closed)
                    '${o.name}: Offener Pfad. Im Objektmenü „Liniengravur“ oder „Schneiden“ wählen oder das Objekt ignorieren.'
                  else
                    '${o.name}: ${o.warning}. Im Objektmenü „Mittellinie bestätigen“ wählen oder das Objekt ignorieren.',
              ].join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Verstanden'),
            ),
          ],
        ),
      );
      return;
    }
    final exportWarnings = [...m.warnings, ...checkGeometry(m)];
    if (exportWarnings.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Exporthinweise prüfen'),
          content: SingleChildScrollView(
            child: Text(
              '${exportWarnings.join('\n')}\n\nTrotzdem exportieren?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Trotzdem exportieren'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Bereinigte SVG speichern',
        fileName:
            '${(filename ?? 'motiv').replaceAll(RegExp(r'\.(svg|png|jpe?g)$', caseSensitive: false), '')}_lightburn.svg',
        type: FileType.custom,
        allowedExtensions: ['svg'],
      );
      if (path != null) {
        await File(path).writeAsString(m.export());
        if (mounted) message('SVG gespeichert: $path');
      }
    } catch (e) {
      if (mounted) message('SVG konnte nicht gespeichert werden: $e');
    }
  }

  void assign(Operation op, Iterable<SvgObject> objects) {
    setState(() {
      for (final o in objects) {
        if (op == Operation.ignore && o.operation != Operation.ignore) {
          removedOperations[o] = o.operation;
        } else if (op != Operation.ignore) {
          removedOperations.remove(o);
        }
        o.operation = op;
        if (op == Operation.ignore) o.selected = false;
      }
    });
  }

  Future<void> selectAtPoint(SvgDocumentModel current, Offset point) async {
    if (splittingRegion) return;
    for (final object in current.objects.reversed.toList()) {
      if (!object.closed || !object.path.contains(point)) continue;
      final hasMultipleContours =
          object.data.indexOf('M', object.data.indexOf('M') + 1) >= 0;
      if (source == null ||
          !selectIndividualRegions ||
          !hasMultipleContours ||
          object.operation == Operation.ignore) {
        setState(() => object.selected = !object.selected);
        return;
      }
      setState(() => splittingRegion = true);
      // Let the progress indicator paint before running the native geometry checks.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted || model != current) return;
      final parts = splitSvgRegion(object, point);
      if (!mounted || model != current) return;
      setState(() {
        splittingRegion = false;
        if (parts != null) {
          final index = current.objects.indexOf(object);
          if (index >= 0) current.objects.replaceRange(index, index + 1, parts);
        }
      });
      if (parts == null) {
        message(
          'Dieser Bereich ist zu komplex oder lässt sich nicht sicher einzeln trennen. Schalte „Einzelbereiche“ aus, um den gesamten Farbpfad auszuwählen.',
        );
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = model;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.auto_fix_high),
            SizedBox(width: 10),
            Text('SVG → LightBurn'),
            SizedBox(width: 14),
            Text(
              'LOKALE VORBEREITUNG',
              style: TextStyle(fontSize: 11, letterSpacing: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.folder_open),
            label: const Text('SVG öffnen'),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: FilledButton.icon(
              onPressed: m == null ? null : save,
              icon: const Icon(Icons.download),
              label: const Text('SVG exportieren'),
            ),
          ),
        ],
      ),
      body: drop.DropTarget(
        onEnter: (_) => setState(() => dragging = true),
        onLeave: () => setState(() => dragging = false),
        onDrop: (d) async {
          setState(() => dragging = false);
          final files = d.items.whereType<drop.DropFileItem>();
          if (files.isNotEmpty && files.first.localPath != null)
            await openPath(files.first.localPath!);
        },
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: dragging
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 4,
            ),
          ),
          child: imagePath != null
              ? ImagePreparation(
                  key: ValueKey(imagePath),
                  path: imagePath!,
                  onVectorized: (result, reference) {
                    setState(() {
                      model = result;
                      vectorReference = reference;
                      showOutlinesOnImage = false;
                      removedOperations.clear();
                      imagePath = null;
                      source = null;
                    });
                  },
                )
              : m == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.draw_outlined,
                        size: 80,
                        color: Colors.teal.shade300,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'SVG für LightBurn vorbereiten',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Datei hier ablegen oder über die Dateiauswahl öffnen.',
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: pick,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('SVG-Datei auswählen'),
                      ),
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Card(
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.preview_outlined),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              filename ?? '',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium,
                                            ),
                                          ),
                                          if (splittingRegion) ...[
                                            const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            const Text(
                                              'Bereich wird geprüft …',
                                            ),
                                            const SizedBox(width: 12),
                                          ],
                                          ...[
                                            Text(
                                              vectorReference == null
                                                  ? 'Konturen'
                                                  : 'Outlines',
                                            ),
                                            Switch(
                                              value: showOutlinesOnImage,
                                              onChanged: (v) => setState(
                                                () => showOutlinesOnImage = v,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                          ],
                                          Text('${m.objects.length} Objekte'),
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Expanded(
                                      child: Container(
                                        color: const Color(0xffe6ecea),
                                        child: LayoutBuilder(
                                          builder: (context, constraints) {
                                            final size = Size(
                                              constraints.maxWidth,
                                              constraints.maxHeight,
                                            );
                                            return InteractiveViewer(
                                              minScale: 1,
                                              maxScale: 12,
                                              child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTapUp: (event) {
                                                  final s = math.min(
                                                    (size.width - 60) / m.width,
                                                    (size.height - 60) /
                                                        m.height,
                                                  );
                                                  if (!s.isFinite || s <= 0)
                                                    return;
                                                  final point =
                                                      (event.localPosition -
                                                          Offset(
                                                            (size.width -
                                                                    m.width *
                                                                        s) /
                                                                2,
                                                            (size.height -
                                                                    m.height *
                                                                        s) /
                                                                2,
                                                          )) /
                                                      s;
                                                  selectAtPoint(m, point);
                                                },
                                                child: Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    if (showOutlinesOnImage &&
                                                        vectorReference != null)
                                                      Builder(
                                                        builder: (context) {
                                                          final scale = math
                                                              .min(
                                                                (size.width -
                                                                        60) /
                                                                    m.width,
                                                                (size.height -
                                                                        60) /
                                                                    m.height,
                                                              );
                                                          if (!scale.isFinite ||
                                                              scale <= 0)
                                                            return const SizedBox.shrink();
                                                          return Positioned(
                                                            left:
                                                                (size.width -
                                                                    m.width *
                                                                        scale) /
                                                                2,
                                                            top:
                                                                (size.height -
                                                                    m.height *
                                                                        scale) /
                                                                2,
                                                            width:
                                                                m.width * scale,
                                                            height:
                                                                m.height *
                                                                scale,
                                                            child: ColoredBox(
                                                              color:
                                                                  Colors.white,
                                                              child: Image.memory(
                                                                vectorReference!,
                                                                fit:
                                                                    BoxFit.fill,
                                                                gaplessPlayback:
                                                                    true,
                                                              ),
                                                            ),
                                                          );
                                                        },
                                                      ),
                                                    CustomPaint(
                                                      painter: Preview(
                                                        m,
                                                        outlinesOnImage:
                                                            showOutlinesOnImage,
                                                        imageUnderlay:
                                                            vectorReference !=
                                                            null,
                                                      ),
                                                      child:
                                                          const SizedBox.expand(),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                            child: Row(
                              children: [
                                _metric(
                                  'Zeichenfläche',
                                  '${fmt(m.width * m.scale)} × ${fmt(m.height * m.scale)} mm',
                                ),
                                const SizedBox(width: 30),
                                _metric(
                                  'Motiv',
                                  '${fmt(m.bounds.width * m.scale)} × ${fmt(m.bounds.height * m.scale)} mm',
                                ),
                                const SizedBox(width: 20),
                                if (m.assumed)
                                  const Expanded(
                                    child: Text(
                                      'Größe basiert auf einer Annahme',
                                      style: TextStyle(
                                        color: Colors.deepOrange,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 410,
                      child: Card(
                        margin: const EdgeInsets.fromLTRB(0, 20, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Aufbereitung',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Text('Import-Auflösung'),
                                      const Spacer(),
                                      DropdownButton<double>(
                                        value: dpi,
                                        items: const [
                                          DropdownMenuItem(
                                            value: 96,
                                            child: Text('96 DPI'),
                                          ),
                                          DropdownMenuItem(
                                            value: 72,
                                            child: Text('72 DPI'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          try {
                                            final parsed = parseSvg(source!, v);
                                            parsed.showSourceColors =
                                                m.showSourceColors;
                                            setState(() {
                                              dpi = v;
                                              model = parsed;
                                            });
                                          } catch (e) {
                                            message('$e');
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                  if (source != null)
                                    SwitchListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Einzelbereiche auswählen',
                                      ),
                                      subtitle: const Text(
                                        'Zusammengefasste Farbpfade bei Bedarf sicher trennen.',
                                      ),
                                      value: selectIndividualRegions,
                                      onChanged: splittingRegion
                                          ? null
                                          : (v) => setState(
                                              () => selectIndividualRegions = v,
                                            ),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed:
                                        splittingRegion ||
                                            !m.objects.any(
                                              (o) =>
                                                  o.selected &&
                                                  o.operation !=
                                                      Operation.ignore,
                                            )
                                        ? null
                                        : () => assign(
                                            Operation.ignore,
                                            m.objects.where((o) => o.selected),
                                          ),
                                    icon: const Icon(Icons.delete_outline),
                                    label: const Text('Auswahl entfernen'),
                                  ),
                                  if (m.objects.any(
                                    (o) =>
                                        o.selected &&
                                        o.operation == Operation.ignore,
                                  ))
                                    TextButton.icon(
                                      onPressed: splittingRegion
                                          ? null
                                          : () => setState(() {
                                              for (final o in m.objects.where(
                                                (o) =>
                                                    o.selected &&
                                                    o.operation ==
                                                        Operation.ignore,
                                              )) {
                                                o.operation =
                                                    removedOperations.remove(
                                                      o,
                                                    ) ??
                                                    Operation.fill;
                                                o.selected = false;
                                              }
                                            }),
                                      icon: const Icon(Icons.restore),
                                      label: const Text(
                                        'Auswahl wiederherstellen',
                                      ),
                                    ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: calibration,
                                          keyboardType:
                                              const TextInputType.numberWithOptions(
                                                decimal: true,
                                              ),
                                          decoration: const InputDecoration(
                                            labelText: 'Bekanntes Maß in mm',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      DropdownButton<String>(
                                        value: dimension,
                                        items: const [
                                          DropdownMenuItem(
                                            value: 'Breite',
                                            child: Text('Breite'),
                                          ),
                                          DropdownMenuItem(
                                            value: 'Höhe',
                                            child: Text('Höhe'),
                                          ),
                                        ],
                                        onChanged: (v) =>
                                            setState(() => dimension = v!),
                                      ),
                                      IconButton(
                                        tooltip:
                                            'Motiv proportional kalibrieren',
                                        onPressed: () {
                                          final value = double.tryParse(
                                            calibration.text.replaceAll(
                                              ',',
                                              '.',
                                            ),
                                          );
                                          final current = dimension == 'Breite'
                                              ? m.bounds.width
                                              : m.bounds.height;
                                          if (value != null &&
                                              value > 0 &&
                                              current > 0) {
                                            setState(
                                              () => m.scale = value / current,
                                            );
                                          } else {
                                            message(
                                              'Bitte ein positives Maß eingeben.',
                                            );
                                          }
                                        },
                                        icon: const Icon(Icons.straighten),
                                      ),
                                    ],
                                  ),
                                  if (m.warnings.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(
                                        '${m.warnings.length} Importhinweis(e): ${m.warnings.join(' Â· ')}',
                                        style: const TextStyle(
                                          color: Colors.deepOrange,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Checkbox(
                                        value:
                                            m.objects.isNotEmpty &&
                                            m.objects.every((o) => o.selected),
                                        onChanged: (v) => setState(() {
                                          for (final o in m.objects) {
                                            o.selected = v ?? false;
                                          }
                                        }),
                                      ),
                                      const Text('Alle auswählen'),
                                      const Spacer(),
                                      PopupMenuButton<Operation>(
                                        tooltip: 'Ausgewählten zuweisen',
                                        onSelected: (op) => assign(
                                          op,
                                          m.objects.where((o) => o.selected),
                                        ),
                                        itemBuilder: (_) => Operation.values
                                            .map(
                                              (o) => PopupMenuItem(
                                                value: o,
                                                child: Text(o.label),
                                              ),
                                            )
                                            .toList(),
                                        child: const Chip(
                                          label: Text('Zuweisen ▾'),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Text(
                                    'Objekte und Bearbeitung',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Originalfarben in Vorschau',
                                    ),
                                    value: m.showSourceColors,
                                    onChanged: (v) =>
                                        setState(() => m.showSourceColors = v),
                                  ),
                                  const Text(
                                    'Bereich im Bild anklicken und „Auswahl entfernen“ wählen. Zum Wiederherstellen den entfernten Bereich in der Objektliste auswählen.',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 1),
                            Expanded(
                              child: ListView.builder(
                                itemCount: m.objects.length,
                                itemBuilder: (context, i) {
                                  final o = m.objects[i];
                                  final issue =
                                      o.operation == Operation.fill && !o.closed
                                      ? 'Offene Kontur: Fläche schließen oder anders zuweisen'
                                      : o.operation != Operation.fill &&
                                            o.operation != Operation.ignore &&
                                            o.warning != null &&
                                            !o.confirmed
                                      ? '${o.warning}: Mittellinie bestätigen'
                                      : null;
                                  return Column(
                                    children: [
                                      ListTile(
                                        dense: true,
                                        leading: Checkbox(
                                          value: o.selected,
                                          onChanged: (v) => setState(
                                            () => o.selected = v ?? false,
                                          ),
                                        ),
                                        title: Text(
                                          o.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          'SVG-Farbe: ${o.sourceColor}${issue == null ? '' : '\n$issue'}',
                                          style: TextStyle(
                                            color: issue == null
                                                ? null
                                                : Colors.deepOrange,
                                          ),
                                        ),
                                        isThreeLine: issue != null,
                                        trailing: PopupMenuButton<String>(
                                          tooltip: 'Bearbeitung',
                                          onSelected: (v) {
                                            if (v == 'confirm') {
                                              setState(
                                                () => o.confirmed = true,
                                              );
                                            } else if (v.startsWith('color:')) {
                                              assign(
                                                Operation.values[int.parse(
                                                  v.substring(6),
                                                )],
                                                m.objects.where(
                                                  (x) =>
                                                      x.sourceColor
                                                          .toLowerCase() ==
                                                      o.sourceColor
                                                          .toLowerCase(),
                                                ),
                                              );
                                            } else {
                                              assign(
                                                Operation.values[int.parse(v)],
                                                [o],
                                              );
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            ...Operation.values.map(
                                              (op) => PopupMenuItem(
                                                value: '${op.index}',
                                                child: Text(op.label),
                                              ),
                                            ),
                                            const PopupMenuDivider(),
                                            ...Operation.values.map(
                                              (op) => PopupMenuItem(
                                                value: 'color:${op.index}',
                                                child: Text(
                                                  'Farbe ${o.sourceColor} → ${op.label}',
                                                ),
                                              ),
                                            ),
                                            if (o.warning != null &&
                                                !o.confirmed)
                                              const PopupMenuItem(
                                                value: 'confirm',
                                                child: Text(
                                                  'Mittellinie bestätigen',
                                                ),
                                              ),
                                          ],
                                          child: Chip(
                                            avatar: CircleAvatar(
                                              backgroundColor:
                                                  o.operation.color,
                                              radius: 7,
                                            ),
                                            label: Text(
                                              o.operation.label
                                                  .split(' · ')
                                                  .first,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const Divider(height: 1),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _metric(String title, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(color: Colors.black54)),
      Text(
        value,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
    ],
  );
  String fmt(double v) => v.toStringAsFixed(2);
}

class Preview extends CustomPainter {
  Preview(this.m, {this.outlinesOnImage = false, this.imageUnderlay = true});
  final SvgDocumentModel m;
  final bool outlinesOnImage;
  final bool imageUnderlay;
  @override
  void paint(Canvas canvas, Size size) {
    const pad = 30.0;
    final s = math.min(
      (size.width - 2 * pad) / m.width,
      (size.height - 2 * pad) / m.height,
    );
    if (!s.isFinite || s <= 0) return;
    canvas.translate(
      (size.width - m.width * s) / 2,
      (size.height - m.height * s) / 2,
    );
    canvas.scale(s);
    if (!outlinesOnImage || !imageUnderlay) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, m.width, m.height),
        Paint()..color = Colors.white,
      );
      if (m.showSourceColors &&
          m.objects.any((o) => o.operation == Operation.ignore)) {
        final tile = 10 / s;
        final paint = Paint()..color = const Color(0xffe6e6e6);
        for (var y = 0; y * tile < m.height; y++) {
          for (var x = 0; x * tile < m.width; x++) {
            if ((x + y).isEven) {
              canvas.drawRect(
                Rect.fromLTWH(
                  x * tile,
                  y * tile,
                  math.min(tile, m.width - x * tile),
                  math.min(tile, m.height - y * tile),
                ),
                paint,
              );
            }
          }
        }
      }
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, m.width, m.height));
    for (final o in m.objects) {
      if (m.showSourceColors && o.operation == Operation.ignore) continue;
      if (outlinesOnImage) {
        if (o.operation != Operation.ignore) {
          canvas.drawPath(
            o.path,
            Paint()
              ..color = o.selected ? Colors.orange : const Color(0xff00e5e5)
              ..style = PaintingStyle.stroke
              ..strokeWidth = (o.selected ? 2 : 1) / s,
          );
        }
        continue;
      }
      if (m.showSourceColors &&
          o.operation != Operation.ignore &&
          o.originalFill != null) {
        final fill = svgSolidColor(o.originalFill);
        final stroke = svgSolidColor(o.originalStroke);
        if (fill != null) {
          canvas.drawPath(
            o.path,
            Paint()
              ..color = fill
              ..style = PaintingStyle.fill,
          );
        } else if (o.originalFill!.toLowerCase() != 'none') {
          canvas.drawPath(
            o.path,
            Paint()
              ..color = Colors.black
              ..style = PaintingStyle.fill,
          );
        }
        if (stroke != null && o.originalStrokeWidth > 0) {
          canvas.drawPath(
            o.path,
            Paint()
              ..color = stroke
              ..style = PaintingStyle.stroke
              ..strokeWidth = o.originalStrokeWidth,
          );
        }
        if (o.selected) {
          canvas.drawPath(
            o.path,
            Paint()
              ..color = Colors.orange
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3 / s,
          );
        }
        continue;
      }
      final hex = svgSolidColor(o.sourceColor) ?? o.operation.color;
      final p = Paint()
        ..color =
            (m.showSourceColors && o.operation != Operation.ignore
                    ? hex
                    : o.operation.color)
                .withValues(alpha: o.operation == Operation.ignore ? 0.35 : 1)
        ..style =
            (m.showSourceColors &&
                    o.closed &&
                    o.operation != Operation.ignore) ||
                o.operation == Operation.fill
            ? PaintingStyle.fill
            : PaintingStyle.stroke
        ..strokeWidth = (o.selected ? 2 : 1) / s;
      canvas.drawPath(o.path, p);
      if (o.selected) {
        canvas.drawPath(
          o.path,
          Paint()
            ..color = Colors.orange
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 / s,
        );
      }
    }
    canvas.restore();
    canvas.drawRect(
      Rect.fromLTWH(0, 0, m.width, m.height),
      Paint()
        ..color = Colors.black26
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 / s,
    );
  }

  @override
  bool shouldRepaint(covariant Preview oldDelegate) => true;
}
