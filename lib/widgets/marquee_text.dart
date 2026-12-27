import 'dart:async';

import 'package:flutter/material.dart';

import '../focus/card_focus_scope.dart';
import '../utils/platform_detector.dart';

/// Plezy+: a one-line text that, on TV, scrolls an overlong text back and
/// forth while its card is focused (after [startDelay], pausing [endPause] at
/// each end). Unfocused, on touch devices, or when the text fits, it is a
/// plain ellipsized [Text].
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  /// Scroll speed in logical pixels per second.
  final double speed;
  final Duration startDelay;
  final Duration endPause;

  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.speed = 40,
    this.startDelay = const Duration(milliseconds: 1500),
    this.endPause = const Duration(seconds: 1),
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  int _run = 0;
  Timer? _pauseTimer;
  double _overflow = 0;
  bool _active = false;

  @override
  void didUpdateWidget(MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) _stop();
  }

  @override
  void dispose() {
    _run++;
    _pauseTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _stop() {
    _run++;
    _pauseTimer?.cancel();
    _active = false;
    _controller.stop();
    _controller.value = 0;
  }

  /// Never completes once stopped, which ends the loop waiting on it.
  Future<void> _pause(Duration duration) {
    final done = Completer<void>();
    _pauseTimer = Timer(duration, done.complete);
    return done.future;
  }

  Future<void> _loop(int run) async {
    bool alive() => mounted && run == _run;
    final travel = Duration(milliseconds: (_overflow / widget.speed * 1000).round().clamp(300, 60000));
    await _pause(widget.startDelay);
    while (alive()) {
      await _controller.animateTo(1, duration: travel, curve: Curves.easeInOut).orCancel.catchError((_) {});
      if (!alive()) return;
      await _pause(widget.endPause);
      if (!alive()) return;
      await _controller.animateTo(0, duration: travel, curve: Curves.easeInOut).orCancel.catchError((_) {});
      if (!alive()) return;
      await _pause(widget.endPause);
    }
  }

  /// Starts or stops the loop after the frame, never during build.
  void _sync(bool shouldRun, double overflow) {
    if (shouldRun == _active && (!shouldRun || overflow == _overflow)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _stop();
      if (!shouldRun) return;
      _overflow = overflow;
      _active = true;
      unawaited(_loop(_run));
    });
  }

  Text _plain() => Text(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);

  @override
  Widget build(BuildContext context) {
    final focused = PlatformDetector.isTV() && CardFocusScope.maybeOf(context) == true;
    if (!focused) {
      _sync(false, 0);
      return _plain();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: DefaultTextStyle.of(context).style.merge(widget.style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final textWidth = painter.width;
        final height = painter.height;
        painter.dispose();
        final maxWidth = constraints.maxWidth;
        final overflow = maxWidth.isFinite ? textWidth - maxWidth : 0.0;
        if (overflow <= 1) {
          _sync(false, 0);
          return _plain();
        }
        _sync(true, overflow);
        return SizedBox(
          width: maxWidth,
          height: height,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) =>
                    Transform.translate(offset: Offset(-overflow * _controller.value, 0), child: child),
                child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
              ),
            ),
          ),
        );
      },
    );
  }
}
