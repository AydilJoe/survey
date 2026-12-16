// Reading a statement on the phone: a PDF's text layer through pdfium
// (pdfrx), or scanned pages and photos through the phone's own text reader.
// The password, if the PDF asks for one, is used for this one open and never
// kept; pictures are dropped after reading. Nothing leaves the phone.
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../scan/phone_kit.dart';
import '../scan/receipt_items.dart' show OcrWord;
import 'statement_parse.dart';

/// Why a PDF couldn't be read.
class StmtReadError implements Exception {
  const StmtReadError(this.code);

  /// "password" (needs one), "wrong-password", "scanned" (no text layer),
  /// "unreadable".
  final String code;
  @override
  String toString() => 'StmtReadError($code)';
}

class StmtRead {
  const StmtRead(this.lines, {this.scanned = false});
  final List<StmtLine> lines;
  final bool scanned;
}

/// One character of a page's text with its box (PDF points, y up).
typedef StmtChar = ({String ch, double l, double t, double r, double b});

const _descenders = 'gjpqyQ';

/// A page's characters → text runs like pdf.js's items: a run breaks at a
/// new line, a wide gap (> 4pt between visible characters) or a baseline
/// jump; its y is the baseline its letters and digits share.
List<StmtPoint> stmtPointsFromChars(List<StmtChar> chars) {
  final out = <StmtPoint>[];
  final run = <StmtChar>[];
  void flush() {
    final vis = [
      for (final c in run)
        if (c.ch.trim().isNotEmpty) c,
    ];
    if (vis.isEmpty) {
      run.clear();
      return;
    }
    final text = run
        .map((c) => c.ch)
        .join()
        .replaceAll(RegExp(r'\s'), ' ')
        .trim();
    final left = vis.map((c) => c.l).reduce((a, b) => a < b ? a : b);
    final right = vis.map((c) => c.r).reduce((a, b) => a > b ? a : b);
    out.add(StmtPoint(left, _baseline(vis), right - left, text));
    run.clear();
  }

  StmtChar? last; // the last visible character
  double? edge; // the right edge of the last character, spaces included
  for (final c in chars) {
    if (c.ch == '\n' || c.ch == '\r') {
      flush();
      last = null;
      edge = null;
      continue;
    }
    final visible = c.ch.trim().isNotEmpty;
    if (visible && last != null) {
      // Glyph boxes are tight, so the gap is measured from the space
      // before this character when there is one.
      final gap = c.l - (edge ?? last.r);
      final h = (last.t - last.b).abs();
      final jump = (c.b - last.b).abs() > (h > 4 ? h : 4);
      if (gap > 4 || gap < -2 || jump) flush();
    }
    run.add(c);
    if (visible) last = c;
    if (c.r > c.l) edge = c.r;
  }
  flush();
  return out;
}

double _baseline(List<StmtChar> vis) {
  final counts = <int, int>{};
  for (final c in vis) {
    if (!RegExp(r'[A-Za-z0-9]').hasMatch(c.ch) || _descenders.contains(c.ch)) {
      continue;
    }
    final k = (c.b * 4).round();
    counts[k] = (counts[k] ?? 0) + 1;
  }
  if (counts.isEmpty) {
    return vis.map((c) => c.b).reduce((a, b) => a < b ? a : b);
  }
  final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.key / 4;
}

/// Starts pdfium once, on the first PDF (tests set their own).
Future<void> Function() stmtPdfInit = () => pdfrxFlutterInitialize();
Future<void>? _pdfReady;

Future<PdfDocument> _open(Uint8List data, String? password) async {
  await (_pdfReady ??= stmtPdfInit());
  try {
    var tried = false;
    return await PdfDocument.openData(
      data,
      passwordProvider: password == null
          ? null
          : () {
              if (tried) return null;
              tried = true;
              return password;
            },
    );
  } on PdfPasswordException {
    throw StmtReadError(password == null ? 'password' : 'wrong-password');
  } catch (_) {
    throw const StmtReadError('unreadable');
  }
}

/// Asks for the PDF's password; null = the person gave up.
typedef StmtPassword = Future<String?> Function(bool wrong);

/// The PDF's text, page by page. Throws [StmtReadError].
Future<StmtRead> readStatementPdf(Uint8List data, {String? password}) async {
  final doc = await _open(data, password);
  try {
    final lines = <StmtLine>[];
    var visible = 0;
    for (final page in doc.pages) {
      final raw = await page.loadText();
      if (raw == null) continue;
      final chars = <StmtChar>[];
      final runes = raw.fullText.split('');
      for (var i = 0; i < runes.length && i < raw.charRects.length; i++) {
        final r = raw.charRects[i];
        chars.add((ch: runes[i], l: r.left, t: r.top, r: r.right, b: r.bottom));
      }
      final pts = stmtPointsFromChars(chars);
      visible += pts.length;
      lines.addAll(stmtLinesFromPoints(pts, page.pageNumber, 2.5));
    }
    if (visible == 0) throw const StmtReadError('scanned');
    return StmtRead(lines);
  } finally {
    await doc.dispose();
  }
}

/// A scanned PDF: each page drawn at [kStmtScanScale] and read by the
/// phone's text reader. [say] reports "page n of m".
Future<StmtRead> readStatementScanPdf(
  Uint8List data, {
  String? password,
  void Function(int n, int of)? say,
}) async {
  final doc = await _open(data, password);
  final dir = await Directory.systemTemp.createTemp('duitful-stmt');
  try {
    final lines = <StmtLine>[];
    final count = doc.pages.length < kStmtScanMaxPages
        ? doc.pages.length
        : kStmtScanMaxPages;
    for (var i = 0; i < count; i++) {
      say?.call(i + 1, count);
      final page = doc.pages[i];
      final w = (page.width * kStmtScanScale).round();
      final h = (page.height * kStmtScanScale).round();
      final image = await page.render(
        width: w,
        height: h,
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
        backgroundColor: 0xffffffff,
      );
      if (image == null) continue;
      final pic = img.Image.fromBytes(
        width: image.width,
        height: image.height,
        bytes: image.pixels.buffer,
        order: img.ChannelOrder.bgra,
      );
      image.dispose();
      final file = File('${dir.path}/p$i.png');
      await file.writeAsBytes(img.encodePng(pic));
      final res = await phoneKit.recognizeText(file.path);
      await file.delete();
      if (res == null) continue;
      lines.addAll(stmtLinesFromWords(_words(res.words), i + 1, w.toDouble()));
    }
    return StmtRead(lines, scanned: true);
  } finally {
    await doc.dispose();
    await dir.delete(recursive: true).catchError((_) => dir);
  }
}

/// Photos of the pages (or the document scanner's): read on the phone,
/// one page each, then forgotten.
Future<StmtRead> readStatementPhotos(
  List<String> paths, {
  void Function(int n, int of)? say,
}) async {
  final lines = <StmtLine>[];
  final count = paths.length < kStmtScanMaxPages
      ? paths.length
      : kStmtScanMaxPages;
  for (var i = 0; i < count; i++) {
    say?.call(i + 1, count);
    final bytes = await File(paths[i]).readAsBytes();
    final pic = img.decodeImage(bytes);
    if (pic == null) continue;
    var path = paths[i];
    var width = pic.width.toDouble();
    File? tmp;
    final side = pic.width > pic.height ? pic.width : pic.height;
    if (side > kStmtScanMaxSide) {
      final k = kStmtScanMaxSide / side;
      final small = img.copyResize(
        pic,
        width: (pic.width * k).round(),
        height: (pic.height * k).round(),
      );
      tmp = File(
        '${Directory.systemTemp.path}/duitful-stmt-$i-${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await tmp.writeAsBytes(img.encodeJpg(small, quality: 90));
      path = tmp.path;
      width = small.width.toDouble();
    }
    final res = await phoneKit.recognizeText(path);
    if (tmp != null) await tmp.delete().catchError((_) => tmp!);
    if (res == null) continue;
    lines.addAll(stmtLinesFromWords(_words(res.words), i + 1, width));
  }
  return StmtRead(lines, scanned: true);
}

List<StmtWord> _words(List<OcrWord> words) => [
  for (final w in words) StmtWord(w.text, w.x0, w.y0, w.x1, w.y1),
];
