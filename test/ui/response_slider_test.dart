import 'package:dwie_cams_app/study/ema_instrument.dart';
import 'package:dwie_cams_app/ui/common/continuous_vas_slider.dart';
import 'package:dwie_cams_app/ui/common/discrete_response_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('discrete slider supports tap and smooth drag from unselected', (
    tester,
  ) async {
    int? value;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SizedBox(
              width: 360,
              child: DiscreteResponseSlider(
                scale: EmaInstrument.standardScale,
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Move the slider to choose 1–7'), findsOneWidget);
    expect(value, isNull);
    expect(find.byKey(const Key('response-slider-thumb')), findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const Key('unselected-response-slider')))
          .height,
      64,
    );
    expect(
      tester.getSize(find.byKey(const Key('response-slider-track'))).height,
      4,
    );
    expect(find.byKey(const Key('response-slider-tick-6')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('response-slider-tick-6'))),
      const Size(4, 4),
    );

    final control = find.byKey(const Key('response-slider'));
    final rect = tester.getRect(control);
    final trackRect = tester.getRect(
      find.byKey(const Key('response-slider-track')),
    );
    final restingThumbRect = tester.getRect(
      find.byKey(const Key('response-slider-thumb')),
    );
    expect(trackRect.left - rect.left, 24);
    expect(rect.right - trackRect.right, 24);
    expect(restingThumbRect.center.dx - rect.left, 24);
    expect(value, isNull);
    await tester.tapAt(Offset(rect.left + 14, rect.center.dy));
    await tester.pump();
    expect(value, 1);

    final gesture = await tester.startGesture(
      Offset(rect.left + 14, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.right - 14, rect.center.dy));
    await tester.pump();
    expect(value, 7);
    expect(
      tester.getSize(find.byKey(const Key('response-slider-thumb'))),
      const Size(24, 24),
    );
    expect(
      find.byKey(const Key('response-slider-active-track')),
      findsOneWidget,
    );
    await gesture.up();

    final semantics = tester.widget<Semantics>(
      find.byKey(const Key('response-slider-semantics')),
    );
    expect(semantics.properties.onIncrease, isNotNull);
    expect(semantics.properties.onDecrease, isNotNull);
    semantics.properties.onDecrease!.call();
    await tester.pump();
    expect(value, 6);
  });

  testWidgets('horizontal slider gesture coexists with vertical scrolling', (
    tester,
  ) async {
    int? value;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: ListView(
              children: <Widget>[
                const SizedBox(height: 300),
                DiscreteResponseSlider(
                  scale: EmaInstrument.standardScale,
                  value: value,
                  onChanged: (next) => setState(() => value = next),
                ),
                const SizedBox(height: 700),
              ],
            ),
          ),
        ),
      ),
    );

    final control = find.byKey(const Key('response-slider'));
    final before = tester.getTopLeft(control).dy;
    await tester.drag(control, const Offset(0, -160));
    await tester.pump();
    expect(tester.getTopLeft(control).dy, lessThan(before));
    expect(value, isNull);
  });

  testWidgets('VAS has no default and reaches both edge values by drag', (
    tester,
  ) async {
    int? value;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: SizedBox(
              width: 360,
              child: ContinuousVasSlider(
                leftAnchor: 'Not at all tired',
                rightAnchor: 'Extremely tired',
                value: value,
                markerKey: const Key('marker'),
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('marker')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('vas-slider-touch-region'))).height,
      64,
    );
    expect(tester.getSize(find.byKey(const Key('vas-slider-track'))).height, 4);
    final rect = tester.getRect(
      find.byKey(const Key('vas-slider-touch-region')),
    );
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.left, rect.center.dy));
    await tester.pump();
    expect(value, 0);
    await gesture.moveTo(Offset(rect.right, rect.center.dy));
    await tester.pump();
    expect(value, 100);
    expect(find.byKey(const Key('vas-slider-active-track')), findsOneWidget);
    await gesture.up();

    final semantics = tester.widget<Semantics>(
      find.byKey(const Key('vas-slider-semantics')),
    );
    expect(semantics.properties.label, contains('Not at all tired'));
    expect(semantics.properties.onIncrease, isNotNull);
    expect(semantics.properties.onDecrease, isNotNull);
    semantics.properties.onDecrease!.call();
    await tester.pump();
    expect(value, 99);
  });
}
