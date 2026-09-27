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
              ? 'Choose a response'
              : '$selected · ${scale.labelFor(selected)}',
          key: const Key('selected-response'),
          textAlign: TextAlign.center,
        ),
        SliderTheme(
          key: selected == null
              ? const Key('unselected-response-slider')
              : const Key('selected-response-slider'),
          data: SliderTheme.of(context).copyWith(
            thumbShape: selected == null ? SliderComponentShape.noThumb : null,
            overlayShape: selected == null
                ? SliderComponentShape.noOverlay
                : null,
            activeTrackColor: selected == null
                ? Theme.of(context).colorScheme.outlineVariant
                : null,
          ),
          child: Slider(
            key: const Key('response-slider'),
            min: scale.values.first.toDouble(),
            max: scale.values.last.toDouble(),
            divisions: scale.values.length - 1,
            value: (selected ?? scale.values.first).toDouble(),
            label: selected?.toString(),
            onChanged: (next) => onChanged(next.round()),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(
              child: Text(
                '${scale.values.first}  ${scale.labelFor(scale.values.first)}',
              ),
            ),
            Flexible(
              child: Text(
                '${scale.values.last}  ${scale.labelFor(scale.values.last)}',
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
