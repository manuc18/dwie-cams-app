import 'package:flutter/material.dart';
import '../../study/ema_instrument.dart';

final class DiscreteResponseSlider extends StatelessWidget {
  const DiscreteResponseSlider({
    required this.scale,
    required this.value,
    required this.onChanged,
    super.key,
  });
  final ResponseScale scale;
  final int? value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final selected = value;
    return Column(
      children: <Widget>[
        Text(
          selected == null
              ? 'Move the slider to choose 1–7'
              : '$selected · ${scale.labelFor(selected)}',
          key: const Key('selected-response'),
          textAlign: TextAlign.center,
        ),
        Slider(
          key: const Key('response-slider'),
          min: 1,
          max: 7,
          divisions: 6,
          value: (selected ?? 1).toDouble(),
          label: selected?.toString(),
          onChanged: (next) => onChanged(next.round()),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(child: Text('1  ${scale.labelFor(1)}')),
            Flexible(
              child: Text('7  ${scale.labelFor(7)}', textAlign: TextAlign.end),
            ),
          ],
        ),
      ],
    );
  }
}
