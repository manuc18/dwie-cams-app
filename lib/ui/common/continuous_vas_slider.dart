import 'package:flutter/material.dart';

final class ContinuousVasSlider extends StatelessWidget {
  const ContinuousVasSlider({
    required this.leftAnchor,
    required this.rightAnchor,
    required this.value,
    required this.onChanged,
    required this.markerKey,
    super.key,
  });

  final String leftAnchor, rightAnchor;
  final int? value;
  final ValueChanged<int> onChanged;
  final Key markerKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: Text(leftAnchor)),
          const SizedBox(width: 12),
          Expanded(child: Text(rightAnchor, textAlign: TextAlign.end)),
        ],
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => onChanged(
            (details.localPosition.dx / constraints.maxWidth * 100)
                .round()
                .clamp(0, 100),
          ),
          onHorizontalDragUpdate: (details) => onChanged(
            (details.localPosition.dx / constraints.maxWidth * 100)
                .round()
                .clamp(0, 100),
          ),
          child: SizedBox(
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  height: 4,
                  color: Theme.of(context).colorScheme.outline,
                ),
                if (value != null)
                  Positioned(
                    key: markerKey,
                    left: (constraints.maxWidth - 20) * value! / 100,
                    child: Container(
                      width: 20,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
