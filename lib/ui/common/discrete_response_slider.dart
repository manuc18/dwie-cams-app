import 'package:flutter/material.dart';

import '../../study/ema_instrument.dart';

final class DiscreteResponseSlider extends StatefulWidget {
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
  State<DiscreteResponseSlider> createState() => _DiscreteResponseSliderState();
}

final class _DiscreteResponseSliderState extends State<DiscreteResponseSlider> {
  static const _touchHeight = 64.0;
  static const _trackHeight = 4.0;
  static const _thumbSize = 24.0;
  static const _trackInset = 24.0;
  double? _dragValue;
  bool _dragging = false;
  int? _lastReported;

  double get _minimum => widget.scale.values.first.toDouble();
  double get _maximum => widget.scale.values.last.toDouble();

  double _valueAt(double x, double width) {
    final usableWidth = (width - 2 * _trackInset).clamp(1.0, double.infinity);
    final fraction = ((x - _trackInset) / usableWidth).clamp(0.0, 1.0);
    return _minimum + fraction * (_maximum - _minimum);
  }

  int _nearest(double value) => widget.scale.values.reduce(
    (left, right) =>
        (left - value).abs() <= (right - value).abs() ? left : right,
  );

  void _report(double value) {
    final nearest = _nearest(value);
    if (_lastReported == nearest && widget.value == nearest) return;
    _lastReported = nearest;
    widget.onChanged(nearest);
  }

  void _tap(TapUpDetails details, double width) {
    setState(() => _dragValue = null);
    _report(_valueAt(details.localPosition.dx, width));
  }

  void _dragStart(DragStartDetails details, double width) {
    final value = _valueAt(details.localPosition.dx, width);
    setState(() {
      _dragging = true;
      _dragValue = value;
    });
    _report(value);
  }

  void _dragUpdate(DragUpdateDetails details, double width) {
    final value = _valueAt(details.localPosition.dx, width);
    setState(() => _dragValue = value);
    _report(value);
  }

  void _dragEnd(DragEndDetails details) {
    final value = _dragValue;
    if (value != null) _report(value);
    setState(() {
      _dragging = false;
      _dragValue = null;
    });
  }

  void _adjust(int direction) {
    final values = widget.scale.values;
    if (widget.value == null) {
      widget.onChanged(direction > 0 ? values.first : values.last);
      return;
    }
    final index = values.indexOf(widget.value!);
    final nextIndex = (index + direction).clamp(0, values.length - 1);
    widget.onChanged(values[nextIndex]);
  }

  int _adjustedValue(int direction) {
    final values = widget.scale.values;
    if (widget.value == null) return direction > 0 ? values.first : values.last;
    final index = values.indexOf(widget.value!);
    return values[(index + direction).clamp(0, values.length - 1)];
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.value;
    return Column(
      children: <Widget>[
        Text(
          selected == null
              ? 'Move the slider to choose ${widget.scale.values.first}–${widget.scale.values.last}'
              : '$selected · ${widget.scale.labelFor(selected)}',
          key: const Key('selected-response'),
          textAlign: TextAlign.center,
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final visualValue = _dragging
                ? _dragValue!
                : selected?.toDouble() ?? _minimum;
            final visualFraction =
                ((visualValue - _minimum) / (_maximum - _minimum)).clamp(
                  0.0,
                  1.0,
                );
            final trackWidth = (width - 2 * _trackInset).clamp(
              1.0,
              double.infinity,
            );
            final colors = Theme.of(context).colorScheme;
            return GestureDetector(
              key: const Key('response-slider'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _tap(details, width),
              onHorizontalDragStart: (details) => _dragStart(details, width),
              onHorizontalDragUpdate: (details) => _dragUpdate(details, width),
              onHorizontalDragEnd: _dragEnd,
              child: Semantics(
                key: const Key('response-slider-semantics'),
                slider: true,
                label: 'Response scale',
                value: selected == null
                    ? 'No response selected'
                    : '$selected, ${widget.scale.labelFor(selected)}',
                increasedValue:
                    '${_adjustedValue(1)}, ${widget.scale.labelFor(_adjustedValue(1))}',
                decreasedValue:
                    '${_adjustedValue(-1)}, ${widget.scale.labelFor(_adjustedValue(-1))}',
                onIncrease: () => _adjust(1),
                onDecrease: () => _adjust(-1),
                child: SizedBox(
                  key: selected == null
                      ? const Key('unselected-response-slider')
                      : const Key('selected-response-slider'),
                  height: _touchHeight,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: <Widget>[
                      Positioned(
                        left: _trackInset,
                        right: _trackInset,
                        child: Container(
                          key: const Key('response-slider-track'),
                          height: _trackHeight,
                          decoration: BoxDecoration(
                            color: colors.outlineVariant,
                            borderRadius: BorderRadius.circular(
                              _trackHeight / 2,
                            ),
                          ),
                        ),
                      ),
                      if (_dragging || selected != null)
                        Positioned(
                          key: const Key('response-slider-active-track'),
                          left: _trackInset,
                          width: trackWidth * visualFraction,
                          child: Container(
                            height: _trackHeight,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(
                                _trackHeight / 2,
                              ),
                            ),
                          ),
                        ),
                      for (
                        var index = 0;
                        index < widget.scale.values.length;
                        index++
                      )
                        Positioned(
                          left:
                              _trackInset +
                              trackWidth *
                                  index /
                                  (widget.scale.values.length - 1) -
                              2,
                          child: Container(
                            key: Key('response-slider-tick-$index'),
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color:
                                  (_dragging || selected != null) &&
                                      index /
                                              (widget.scale.values.length -
                                                  1) <=
                                          visualFraction
                                  ? colors.onPrimary.withValues(alpha: 0.38)
                                  : colors.outline.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      Positioned(
                        key: const Key('response-slider-thumb'),
                        left:
                            _trackInset +
                            trackWidth * visualFraction -
                            _thumbSize / 2,
                        child: Container(
                          width: _thumbSize,
                          height: _thumbSize,
                          decoration: BoxDecoration(
                            color: colors.primary,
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
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(
              child: Text(
                '${widget.scale.values.first}  ${widget.scale.labelFor(widget.scale.values.first)}',
              ),
            ),
            Flexible(
              child: Text(
                '${widget.scale.values.last}  ${widget.scale.labelFor(widget.scale.values.last)}',
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
