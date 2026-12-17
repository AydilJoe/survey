// Setters below need private fields, so the constructor assigns them.
// ignore_for_file: prefer_initializing_formals

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A bento box of cards: each card drops into the column that is shortest
/// so far, then the columns are evened out so the group ends on one
/// straight edge, with no ragged gaps. The extra height is shared among
/// the cards of a short column, so no one card is left mostly empty.
///
/// Fewer cards than columns share the row's width between them, so a
/// lone card never sits beside an empty half.
class BentoGroup extends MultiChildRenderObjectWidget {
  const BentoGroup({
    super.key,
    required this.columns,
    required this.gap,
    this.rowGap = 0,
    required super.children,
  });

  /// Most columns the group may use.
  final int columns;

  /// Space between columns.
  final double gap;

  /// Space added between cards in a column, beyond their own margins.
  final double rowGap;

  @override
  RenderBento createRenderObject(BuildContext context) =>
      RenderBento(columns: columns, gap: gap, rowGap: rowGap);

  @override
  void updateRenderObject(BuildContext context, RenderBento renderObject) {
    renderObject
      ..columns = columns
      ..gap = gap
      ..rowGap = rowGap;
  }
}

class BentoParentData extends ContainerBoxParentData<RenderBox> {}

/// Where each card lands: its column, top and height.
class BentoSlot {
  const BentoSlot(this.column, this.top, this.height);
  final int column;
  final double top;
  final double height;
}

/// The packing on its own, so a test can check it without drawing.
/// [heights] are the cards' natural heights, in order.
({List<BentoSlot> slots, int used, double height}) packBento(
  List<double> heights,
  int columns,
  double rowGap,
) {
  final used = math.max(1, math.min(columns, heights.length));
  final bottoms = List<double>.filled(used, 0);
  final cols = List.generate(used, (_) => <int>[]);
  final colOf = <int>[];
  for (var i = 0; i < heights.length; i++) {
    var c = 0;
    for (var j = 1; j < used; j++) {
      if (bottoms[j] < bottoms[c] - 0.5) c = j;
    }
    colOf.add(c);
    if (cols[c].isNotEmpty) bottoms[c] += rowGap;
    bottoms[c] += heights[i];
    cols[c].add(i);
  }
  final total = bottoms.fold<double>(0, math.max);
  final out = List<double>.from(heights);
  for (var c = 0; c < used; c++) {
    final extra = total - bottoms[c];
    if (extra <= 0.5 || cols[c].isEmpty) continue;
    for (final i in cols[c]) {
      out[i] += extra / cols[c].length;
    }
  }
  final slots = List<BentoSlot>.filled(
    heights.length,
    const BentoSlot(0, 0, 0),
  );
  for (var c = 0; c < used; c++) {
    var y = 0.0;
    for (final i in cols[c]) {
      slots[i] = BentoSlot(c, y, out[i]);
      y += out[i] + rowGap;
    }
  }
  return (slots: slots, used: used, height: total);
}

class RenderBento extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, BentoParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, BentoParentData> {
  RenderBento({required int columns, required double gap, double rowGap = 0})
    : _columns = columns,
      _gap = gap,
      _rowGap = rowGap;

  int _columns;
  set columns(int v) {
    if (v == _columns) return;
    _columns = v;
    markNeedsLayout();
  }

  double _gap;
  set gap(double v) {
    if (v == _gap) return;
    _gap = v;
    markNeedsLayout();
  }

  double _rowGap;
  set rowGap(double v) {
    if (v == _rowGap) return;
    _rowGap = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! BentoParentData) {
      child.parentData = BentoParentData();
    }
  }

  List<RenderBox> get _kids {
    final out = <RenderBox>[];
    var c = firstChild;
    while (c != null) {
      out.add(c);
      c = childAfter(c);
    }
    return out;
  }

  double _colWidth(double width, int used) =>
      math.max(0, (width - (used - 1) * _gap) / used);

  Size _measure(BoxConstraints constraints, {required bool dry}) {
    final kids = _kids;
    final width = constraints.maxWidth;
    if (kids.isEmpty) return constraints.constrain(Size(width, 0));
    final used = math.max(1, math.min(_columns, kids.length));
    final w = _colWidth(width, used);
    final loose = BoxConstraints(minWidth: w, maxWidth: w);
    final heights = [
      for (final k in kids)
        dry
            ? k.getDryLayout(loose).height
            : (k..layout(loose, parentUsesSize: true)).size.height,
    ];
    final pack = packBento(heights, _columns, _rowGap);
    if (!dry) {
      for (var i = 0; i < kids.length; i++) {
        final s = pack.slots[i];
        final k = kids[i];
        if ((s.height - heights[i]).abs() > 0.5) {
          k.layout(BoxConstraints.tightFor(width: w, height: s.height));
        }
        (k.parentData! as BentoParentData).offset = Offset(
          s.column * (w + _gap),
          s.top,
        );
      }
    }
    return constraints.constrain(Size(width, pack.height));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _measure(constraints, dry: true);

  @override
  void performLayout() {
    size = _measure(constraints, dry: false);
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _measure(BoxConstraints(maxWidth: width), dry: true).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
