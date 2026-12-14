// docReadText (app/doc-read.js): a PDF (its text layer, else OCR of its
// pages) or photos → the text, read on the phone. Used by the Kira AI+
// document readers (loan letter, pay-later plan, fund statement).
import '../i18n.dart';
import 'statement_read.dart' show StmtRead, StmtReadError;
import 'statement_sheet.dart';

/// Why nothing could be read, in words for the person.
class DocReadFailed implements Exception {
  const DocReadFailed(this.message);
  final String message;
}

String get kDocNoText =>
    tr("Couldn't read any text on this. Try a sharper photo.");

/// At most 16000 characters; throws [DocReadFailed].
Future<String> docReadText(
  List<StmtPicked> files,
  void Function(String) say,
) async {
  void pageSay(int a, int b) =>
      say(tr('Reading page {n} of {m} on your phone…', {'n': a, 'm': b}));
  say(tr('Reading on your phone…'));
  StmtRead read;
  try {
    final pdf = files.where((f) => f.pdf).firstOrNull;
    if (pdf != null) {
      final data = await stmtReadBytes(pdf.path);
      try {
        read = await stmtReadPdf(data);
      } on StmtReadError catch (e) {
        if (e.code != 'scanned') rethrow;
        read = await stmtReadScanPdf(data, say: pageSay);
      }
    } else {
      read = await stmtReadPhotos([
        for (final f in files) f.path,
      ], say: pageSay);
    }
  } on StmtReadError catch (e) {
    throw DocReadFailed(
      e.code == 'password' || e.code == 'wrong-password'
          ? tr('This PDF has a password. Open it first, or use a photo.')
          : kDocNoText,
    );
  } catch (_) {
    throw DocReadFailed(kDocNoText);
  }
  var text = [for (final l in read.lines) l.text].join('\n');
  if (text.length > 16000) text = text.substring(0, 16000);
  if (text.trim().isEmpty) throw DocReadFailed(kDocNoText);
  return text;
}
