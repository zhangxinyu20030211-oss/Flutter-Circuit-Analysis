import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:test20_example/mos_equiv_painter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final isNmos in [true, false]) {
    for (final width in [680.0, 1000.0]) {
      test('${isNmos ? 'NMOS' : 'PMOS'} HF model at width $width', () async {
        const height = 260.0;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawColor(Colors.white, BlendMode.src);
        MosEquivPainter(
          isNmos: isNmos,
          mode: MosEquivMode.smallSignalHF,
        ).paint(canvas, Size(width, height));
        final picture = recorder.endRecording();
        final image = await picture.toImage(width.toInt(), height.toInt());
        final raw = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        final left = width * 0.36;
        final eqWidth = width * 0.63;
        final gateX = left + eqWidth * 0.12;
        final gmX = left + eqWidth * 0.45;
        final roX = left + eqWidth * 0.68;
        final bulkX = left + eqWidth * 0.88;
        const top = height * 0.04;
        const eqHeight = height * 0.92;
        const dY = top + eqHeight * 0.30;
        const sY = top + eqHeight * 0.70;
        final midX = (gateX + gmX) / 2;
        int red(double x, double y) =>
            raw[((y.round() * width.toInt() + x.round()) * 4)];
        // Cgd separates G from the drain rail; there is no wire through its gap.
        expect(red(midX, dY), greaterThan(245));
        expect(red(midX - 14, dY), lessThan(180));
        expect(red(midX + 14, dY), lessThan(180));
        // Cgs also has a visible gap between its plates.
        expect(red(gateX, (dY + sY) / 2), greaterThan(245));
        // Both D-S branches join the correct rails, including the right-hand
        // junctions used for Cdb and Csb.
        for (final x in [gmX, roX]) {
          expect(red(x, dY + 10), lessThan(180));
          expect(red(x, sY - 10), lessThan(180));
        }
        expect(red((gmX + roX) / 2, dY), lessThan(180));
        expect(red((roX + bulkX) / 2, sY), lessThan(180));
        // Cdb and Csb have separated plates on the branches to AC ground.
        final cdbY = (top + 12 + dY) / 2;
        final csbY = (sY + top + eqHeight - 12) / 2;
        expect(red(bulkX, cdbY), greaterThan(245));
        expect(red(bulkX, csbY), greaterThan(245));
        expect(red(bulkX, cdbY - 10), lessThan(180));
        expect(red(bulkX, csbY + 10), lessThan(180));
        // The teal arrowhead is below the midpoint for NMOS, above for PMOS.
        int tealPixels(double y) {
          var count = 0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -4; dx <= 4; dx++) {
              final index =
                  (((y.round() + dy) * width.toInt() + gmX.round() + dx) * 4);
              if (raw[index] < 60 &&
                  raw[index + 1] < 160 &&
                  raw[index + 2] < 150)
                count++;
            }
          }
          return count;
        }

        final middle = (dY + sY) / 2;
        final upper = tealPixels(middle - 10);
        final lower = tealPixels(middle + 10);
        expect(isNmos ? lower : upper, greaterThan(isNmos ? upper : lower));
        image.dispose();
        picture.dispose();
      });
    }
  }
}
