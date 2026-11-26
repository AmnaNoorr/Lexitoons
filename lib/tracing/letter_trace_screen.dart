import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'trace_models.dart';

class LetterTraceScreen extends StatefulWidget {
  const LetterTraceScreen({
    super.key,
    required this.svgAsset,
    required this.traceJsonAsset,
  });

  final String svgAsset;
  final String traceJsonAsset;

  @override
  State<LetterTraceScreen> createState() => _LetterTraceScreenState();
}

class _LetterTraceScreenState extends State<LetterTraceScreen> {
  static const double corridorPixels = 28;
  static const double startPixels = 32;

  late Future<TraceData> _dataFuture;
  TraceData? _currentData;

  int _strokeIndex = 0;
  int _nextPointIndex = 0;

  bool _isTracing = false;
  bool _pendingStrokeComplete = false;
  bool _complete = false;

  String _message = 'Touch the blue dot to start tracing';

  // Each inner list represents one continuous finger movement.
  final List<List<Offset>> _fingerStrokes = [];

  @override
  void initState() {
    super.initState();
    _dataFuture = _loadTraceData();
  }

  Future<TraceData> _loadTraceData() async {
    final jsonString = await rootBundle.loadString(widget.traceJsonAsset);
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    return TraceData.fromJson(decoded);
  }

  Offset _toPixels(Offset normalized, Size size) {
    return Offset(
      normalized.dx * size.width,
      normalized.dy * size.height,
    );
  }

  bool get _hasActiveStroke =>
      !_complete && _strokeIndex < (_currentData?.strokes.length ?? 0);

  bool get _currentIsDot {
    if (!_hasActiveStroke) return false;
    return _currentData!.strokes[_strokeIndex].kind.contains('dot');
  }

  void _onPanStart(DragStartDetails details, Size size) {
    // Show the finger wherever it touches.
    setState(() {
      _fingerStrokes.add([details.localPosition]);
      _isTracing = false;
    });

    if (!_hasActiveStroke) return;

    final stroke = _currentData!.strokes[_strokeIndex];

    if (stroke.points.isEmpty || stroke.kind == 'needs_manual_path') {
      setState(() => _message = 'This guide needs to be corrected');
      return;
    }

    final targetIndex = _currentIsDot
        ? 0
        : _nextPointIndex.clamp(0, stroke.points.length - 1).toInt();

    final target = _toPixels(stroke.points[targetIndex], size);

    if ((details.localPosition - target).distance <= startPixels) {
      setState(() {
        _pendingStrokeComplete = _currentIsDot;
        _isTracing = !_currentIsDot;
        _message = _currentIsDot
            ? 'Good! Lift your finger for the next part'
            : 'Good! Follow the guide, then lift your finger';
      });
    } else {
      setState(() {
        _message = 'Finger shown in blue. Touch closer to the blue start dot';
      });
    }
  }

  void _onPanUpdate(DragUpdateDetails details, Size size) {
    // Draw the finger movement even when it is outside the guide.
    setState(() {
      if (_fingerStrokes.isEmpty) {
        _fingerStrokes.add([details.localPosition]);
      } else {
        _fingerStrokes.last.add(details.localPosition);
      }
    });

    // Count tracing progress only if this movement began near the guide.
    if (!_isTracing || !_hasActiveStroke || _pendingStrokeComplete) return;

    final stroke = _currentData!.strokes[_strokeIndex];
    if (stroke.points.length < 2) return;

    // Allow each touch sample to catch up to later guide points.
    final remaining = stroke.points.length - _nextPointIndex;
    final lookAhead = math.max(1, stroke.points.length ~/ 8);
    final lastCandidate = math.min(
      stroke.points.length - 1,
      _nextPointIndex + math.min(lookAhead, remaining),
    );

    var bestIndex = _nextPointIndex;
    var bestDistance = double.infinity;

    for (var i = _nextPointIndex; i <= lastCandidate; i++) {
      final target = _toPixels(stroke.points[i], size);
      final distance = (details.localPosition - target).distance;

      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }

    if (bestDistance <= corridorPixels) {
      setState(() {
        _nextPointIndex = bestIndex;

        if (_nextPointIndex >= stroke.points.length - 1) {
          _pendingStrokeComplete = true;
          _message = 'Stroke complete! Lift your finger';
        }
      });
    } else {
      setState(() {
        _message = 'Finger shown in blue. Move closer to the guide';
      });
    }
  }

  void _onTapDown(TapDownDetails details) {
    // Show taps as blue dots too.
    setState(() {
      _fingerStrokes.add([details.localPosition]);
    });
  }

  void _onTapUp(TapUpDetails details, Size size) {
    if (!_hasActiveStroke || !_currentIsDot) return;

    final stroke = _currentData!.strokes[_strokeIndex];
    if (stroke.points.isEmpty) return;

    final target = _toPixels(stroke.points.first, size);

    if ((details.localPosition - target).distance <= startPixels) {
      setState(() {
        _pendingStrokeComplete = true;
        _message = 'Good! Next, trace the following part';
      });
      _completeCurrentStroke();
    } else {
      setState(() {
        _message = 'Your tap is shown in blue. Tap closer to the dot';
      });
    }
  }

  void _onPanEnd(DragEndDetails details) {
    if (!_pendingStrokeComplete) {
      setState(() {
        _isTracing = false;
        _message = _nextPointIndex == 0
            ? 'Try again: follow the guide from the blue dot'
            : 'Good start! Continue from the orange guide';
      });
      return;
    }

    _completeCurrentStroke();
  }

  void _completeCurrentStroke() {
    if (!_pendingStrokeComplete || !_hasActiveStroke) return;

    setState(() {
      _strokeIndex++;
      _nextPointIndex = 0;
      _isTracing = false;
      _pendingStrokeComplete = false;

      if (_strokeIndex >= _currentData!.strokes.length) {
        _complete = true;
        _message = 'You did it!';
      } else {
        _message = 'Now trace the next part';
      }
    });
  }

  void _reset() {
    setState(() {
      _strokeIndex = 0;
      _nextPointIndex = 0;
      _isTracing = false;
      _pendingStrokeComplete = false;
      _complete = false;
      _fingerStrokes.clear();
      _message = 'Touch the blue dot to start tracing';
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TraceData>(
      future: _dataFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load tracing data: ${snapshot.error}'),
              ),
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        _currentData = snapshot.data!;
        final data = snapshot.data!;

        if (data.strokes.isEmpty) {
          return const Scaffold(
            body: Center(child: Text('This trace JSON contains no strokes.')),
          );
        }

        return Scaffold(
          backgroundColor: const Color(0xFF78C83D),
          body: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    _message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (data.reviewRequired)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Guide is an auto-generated draft'),
                  ),
                const SizedBox(height: 12),
                Expanded(
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.all(20),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFD27A),
                        border: Border.all(
                          color: const Color(0xFFFF6D9C),
                          width: 14,
                        ),
                        borderRadius: BorderRadius.circular(52),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final scale = math.min(
                            constraints.maxWidth / data.viewBoxWidth,
                            constraints.maxHeight / data.viewBoxHeight,
                          ).toDouble();

                          final width = data.viewBoxWidth * scale;
                          final height = data.viewBoxHeight * scale;
                          final size = Size(width, height);

                          return Center(
                            child: SizedBox(
                              width: width,
                              height: height,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (details) =>
                                    _onPanStart(details, size),
                                onPanUpdate: (details) =>
                                    _onPanUpdate(details, size),
                                onPanEnd: _onPanEnd,
                                onTapDown: _onTapDown,
                                onTapUp: (details) => _onTapUp(details, size),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    SvgPicture.asset(
                                      widget.svgAsset,
                                      fit: BoxFit.fill,
                                      colorFilter: const ColorFilter.mode(
                                        Color(0xFFC3A66B),
                                        BlendMode.srcIn,
                                      ),
                                    ),
                                    IgnorePointer(
                                      child: CustomPaint(
                                        painter: _TracePainter(
                                          data: data,
                                          activeStrokeIndex: _strokeIndex,
                                          nextPointIndex: _nextPointIndex,
                                          complete: _complete,
                                          fingerStrokes: _fingerStrokes,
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
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: FilledButton.tonal(
                    onPressed: _reset,
                    child: const Text('Try again'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TracePainter extends CustomPainter {
  const _TracePainter({
    required this.data,
    required this.activeStrokeIndex,
    required this.nextPointIndex,
    required this.complete,
    required this.fingerStrokes,
  });

  final TraceData data;
  final int activeStrokeIndex;
  final int nextPointIndex;
  final bool complete;
  final List<List<Offset>> fingerStrokes;

  @override
  void paint(Canvas canvas, Size size) {
    Offset px(Offset point) {
      return Offset(point.dx * size.width, point.dy * size.height);
    }

    final faintPaint = Paint()
      ..color = const Color(0xFF8B6F3D).withOpacity(0.65)
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final activePaint = Paint()
      ..color = const Color(0xFFFF8A00)
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final donePaint = Paint()
      ..color = Colors.green
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final fingerPaint = Paint()
      ..color = const Color(0xFF1687C9)
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    // Draw the tracing guides and the currently active progress.
    for (var strokeIndex = 0;
        strokeIndex < data.strokes.length;
        strokeIndex++) {
      final stroke = data.strokes[strokeIndex];
      if (stroke.points.isEmpty) continue;

      final path = Path();
      final first = px(stroke.points.first);
      path.moveTo(first.dx, first.dy);

      for (final point in stroke.points.skip(1)) {
        final p = px(point);
        path.lineTo(p.dx, p.dy);
      }

      if (stroke.points.length == 1) {
        canvas.drawCircle(first, 6, faintPaint..style = PaintingStyle.fill);
        faintPaint.style = PaintingStyle.stroke;
      } else {
        canvas.drawPath(path, faintPaint);
      }

      if (strokeIndex < activeStrokeIndex || complete) {
        if (stroke.points.length > 1) {
          canvas.drawPath(path, donePaint);
        }
        continue;
      }

      if (strokeIndex != activeStrokeIndex) continue;

      if (stroke.points.length == 1) {
        canvas.drawCircle(first, 8, activePaint..style = PaintingStyle.fill);
        activePaint.style = PaintingStyle.stroke;
      } else {
        final progress = Path()..moveTo(first.dx, first.dy);
        final last =
            nextPointIndex.clamp(0, stroke.points.length - 1).toInt();

        for (var i = 1; i <= last; i++) {
          final p = px(stroke.points[i]);
          progress.lineTo(p.dx, p.dy);
        }

        if (nextPointIndex > 0) {
          canvas.drawPath(progress, activePaint);
        }
      }

      // Blue marker shows the start of the active guide stroke.
      canvas.drawCircle(
        first,
        7,
        Paint()..color = const Color(0xFF23A6D5),
      );
    }

    // Highlight every JSON stroke marked as a dot.
    final dotRadius =
        math.max(14.0, math.min(28.0, size.shortestSide * 0.04)).toDouble();

    for (final stroke in data.strokes) {
      if (!stroke.kind.contains('dot') || stroke.points.isEmpty) continue;

      final center = px(stroke.points.first);

      // Soft halo.
      canvas.drawCircle(
        center,
        dotRadius,
        Paint()..color = const Color(0x5535A8D8),
      );

      // Bright center.
      canvas.drawCircle(
        center,
        dotRadius * 0.45,
        Paint()..color = const Color(0xFF1687C9),
      );
    }

    // Draw the child's actual finger movement on top of the guides.
    for (final fingerStroke in fingerStrokes) {
      if (fingerStroke.isEmpty) continue;

      if (fingerStroke.length == 1) {
        canvas.drawCircle(
          fingerStroke.first,
          5,
          Paint()..color = const Color(0xFF1687C9),
        );
        continue;
      }

      final fingerPath = Path()
        ..moveTo(fingerStroke.first.dx, fingerStroke.first.dy);

      for (final point in fingerStroke.skip(1)) {
        fingerPath.lineTo(point.dx, point.dy);
      }

      canvas.drawPath(fingerPath, fingerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TracePainter oldDelegate) => true;
}