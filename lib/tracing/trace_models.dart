import 'package:flutter/material.dart';

/// One ordered candidate guide loaded from a sibling *.trace.json file.
class TraceStroke {
  const TraceStroke({
    required this.id,
    required this.kind,
    required this.order,
    required this.points,
  });

  final String id;
  final String kind;
  final int order;
  final List<Offset> points;

  factory TraceStroke.fromJson(Map<String, dynamic> json) {
    final rawPoints = json['points'] as List<dynamic>? ?? const [];
    return TraceStroke(
      id: json['id'] as String? ?? 'stroke',
      kind: json['kind'] as String? ?? 'stroke',
      order: (json['order'] as num?)?.toInt() ?? 0,
      points: rawPoints.map((rawPoint) {
        final pair = rawPoint as List<dynamic>;
        return Offset(
          (pair[0] as num).toDouble(),
          (pair[1] as num).toDouble(),
        );
      }).toList(growable: false),
    );
  }
}

class TraceData {
  const TraceData({
    required this.viewBoxWidth,
    required this.viewBoxHeight,
    required this.reviewRequired,
    required this.strokes,
  });

  final double viewBoxWidth;
  final double viewBoxHeight;
  final bool reviewRequired;
  final List<TraceStroke> strokes;

  factory TraceData.fromJson(Map<String, dynamic> json) {
    final viewBox = json['viewBox'] as List<dynamic>;
    final rawStrokes = json['strokes'] as List<dynamic>? ?? const [];
    final strokes = rawStrokes
        .map((item) => TraceStroke.fromJson(item as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));

    return TraceData(
      // viewBox schema is [minX, minY, width, height]. Guide points are normalized.
      viewBoxWidth: (viewBox[2] as num).toDouble(),
      viewBoxHeight: (viewBox[3] as num).toDouble(),
      reviewRequired: json['review_required'] as bool? ?? true,
      strokes: List.unmodifiable(strokes),
    );
  }
}
