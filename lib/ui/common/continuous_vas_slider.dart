import 'package:flutter/material.dart';

final class ContinuousVasSlider extends StatefulWidget {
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
  State<ContinuousVasSlider> createState() => _ContinuousVasSliderState();
}

final class _ContinuousVasSliderState extends State<ContinuousVasSlider> {
  static const _touchHeight = 64.0;
  static const _trackHeight = 4.0;
  static const _markerWidth = 24.0;
  double? _dragValue;

  double _valueAt(double x, double width) {
    const inset = _markerWidth / 2;
    final usable = (width - _markerWidth).clamp(1.0, double.infinity);
    return (((x - inset) / usable) * 100).clamp(0.0, 100.0);
  }

  void _update(double x, double width, {required bool dragging}) {
    final next = _valueAt(x, width);
    if (dragging) setState(() => _dragValue = next);
    widget.onChanged(next.round());
  }

  void _adjust(int direction) {
    if (widget.value == null) {
      widget.onChanged(direction > 0 ? 0 : 100);
      return;
    }
    widget.onChanged((widget.value! + direction).clamp(0, 100));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(
        widget.value == null
            ? 'Move the slider to choose a response'
            : '${widget.value} of 100',
        key: const Key('selected-vas-response'),
        textAlign: TextAlign.center,
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final shownValue = _dragValue ?? widget.value?.toDouble();
          const inset = _markerWidth / 2;
          final trackWidth = (width - _markerWidth).clamp(1.0, double.infinity);
          return Semantics(
            key: const Key('vas-slider-semantics'),
            slider: true,
            label:
                'Visual analogue scale from ${widget.leftAnchor} to ${widget.rightAnchor}',
            value: widget.value == null
                ? 'No response selected'
                : '${widget.value} of 100',
            increasedValue:
                '${widget.value == null ? 0 : (widget.value! + 1).clamp(0, 100)} of 100',
            decreasedValue:
                '${widget.value == null ? 100 : (widget.value! - 1).clamp(0, 100)} of 100',
            onIncrease: () => _adjust(1),
            onDecrease: () => _adjust(-1),
            child: GestureDetector(
              key: const Key('vas-slider-touch-region'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                setState(() => _dragValue = null);
                _update(details.localPosition.dx, width, dragging: false);
              },
              onHorizontalDragStart: (details) =>
                  _update(details.localPosition.dx, width, dragging: true),
              onHorizontalDragUpdate: (details) =>
                  _update(details.localPosition.dx, width, dragging: true),
              onHorizontalDragEnd: (_) => setState(() => _dragValue = null),
              child: SizedBox(
                height: _touchHeight,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    Positioned(
                      left: inset,
                      right: inset,
                      child: Container(
                        key: const Key('vas-slider-track'),
                        height: _trackHeight,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outline,
                          borderRadius: BorderRadius.circular(_trackHeight / 2),
                        ),
                      ),
                    ),
                    if (shownValue != null)
                      Positioned(
                        key: widget.markerKey,
                        left:
                            inset +
                            trackWidth * shownValue / 100 -
                            _markerWidth / 2,
                        child: Container(
                          width: _markerWidth,
                          height: _markerWidth,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle,
                            boxShadow: const <BoxShadow>[
                              BoxShadow(
                                blurRadius: 3,
                                offset: Offset(0, 1),
                                color: Color(0x33000000),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (shownValue != null)
                      Positioned(
                        key: const Key('vas-slider-active-track'),
                        left: inset,
                        width: trackWidth * shownValue / 100,
                        child: Container(
                          height: _trackHeight,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(
                              _trackHeight / 2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: Text('0  ${widget.leftAnchor}')),
          const SizedBox(width: 12),
          Expanded(
            child: Text('100  ${widget.rightAnchor}', textAlign: TextAlign.end),
          ),
        ],
      ),
    ],
  );
}
