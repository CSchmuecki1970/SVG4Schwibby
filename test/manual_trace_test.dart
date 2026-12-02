import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/manual_trace.dart';
import 'package:svg_builder/svg_model.dart';

void main() {
  testWidgets('freehand drag creates a finely sampled exportable path', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('trace_widget_'),
    );
    addTearDown(() => dir!.delete(recursive: true));
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      const Rect.fromLTWH(50, 20, 50, 60),
      Paint()..color = Colors.black,
    );
    final picture = recorder.endRecording();
    final file = File('${dir!.path}${Platform.pathSeparator}image.png');
    await tester.runAsync(() async {
      final image = await picture.toImage(100, 100);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    });
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SvgDocumentModel? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<SvgDocumentModel>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ManualTrace(path: file.path),
                  ),
                );
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    for (
      var i = 0;
      i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final surface = find.byWidgetPredicate(
      (w) => w is GestureDetector && w.onPanUpdate != null,
    );
    expect(surface, findsOneWidget);
    final rect = tester.getRect(surface);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: Offset(rect.center.dx - 6, rect.center.dy),
    );
    await mouse.moveTo(Offset(rect.center.dx - 6, rect.center.dy));
    await tester.pump();
    expect(find.text('Kante gefunden'), findsOneWidget);
    await mouse.removePointer();
    final gesture = await tester.startGesture(
      Offset(rect.center.dx - 6, rect.center.dy - 50),
    );
    await gesture.moveTo(Offset(rect.center.dx - 6, rect.center.dy + 50));
    await gesture.up();
    await tester.pump();
    final text = tester
        .widget<Text>(find.textContaining('Aktueller Pfad:'))
        .data!;
    final count = int.parse(RegExp(r'\d+').firstMatch(text)!.group(0)!);
    expect(count, greaterThan(20));
    await tester.ensureVisible(find.text('Offen abschließen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offen abschließen'));
    await tester.pump();
    await tester.ensureVisible(find.text('Punkte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Punkte'));
    await tester.pump();
    await tester.tapAt(
      Offset(rect.left + rect.width * .7, rect.top + rect.height * .2),
    );
    await tester.pump();
    await tester.tapAt(
      Offset(rect.left + rect.width * .5, rect.top + rect.height * .5),
    );
    await tester.pump();
    final connected = tester
        .widget<Text>(find.textContaining('Aktueller Pfad:'))
        .data!;
    expect(
      int.parse(RegExp(r'\d+').firstMatch(connected)!.group(0)!),
      greaterThan(2),
    );
    await tester.ensureVisible(find.text('Punkt zurück'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Punkt zurück'));
    await tester.pump();
    expect(find.text('Aktueller Pfad: 1 Punkte'), findsOneWidget);
    await tester.tapAt(
      Offset(rect.left + rect.width * .5, rect.top + rect.height * .5),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Offen abschließen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offen abschließen'));
    await tester.pump();
    await tester.tap(find.text('Pfade übernehmen'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.objects.length, 2);
    expect(result!.objects.first.closed, false);
    expect('L'.allMatches(result!.objects.first.data).length, greaterThan(20));
    expect(result!.objects.first.path.getBounds().left, closeTo(50, .1));
    expect(result!.objects.first.path.getBounds().right, closeTo(50, .1));
    expect(result!.objects.last.path.getBounds().left, closeTo(50, .1));
    expect(result!.objects.last.path.getBounds().top, closeTo(20, .1));
  });
}
