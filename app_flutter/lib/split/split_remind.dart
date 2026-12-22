// The three wordings of a reminder: a gentle one, the short one-liner, and
// one in the other language people here text in (Malay; English when the app
// is already in Malay). Only the opening line changes: how to pay and the
// link follow as before (SplitBook.shareText).
import '../data/js.dart' show isIsoDay;
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import 'split_core.dart';

enum RemindTone { gentle, short, other }

String remindToneLabel(RemindTone t) => switch (t) {
  RemindTone.gentle => tr('Gentle'),
  RemindTone.short => tr('Short'),
  RemindTone.other => appLang == 'ms' ? 'English' : tr('Malay'),
};

/// The opening line; null = the short one shareText writes itself.
String? remindHead(SplitBook b, Json rec, Json person, RemindTone tone) {
  if (tone == RemindTone.short) return null;
  final name = '${person['name']}';
  final a = formatRm((SplitBook.personRemaining(person) * 100).round());
  final title = '${rec['title'] ?? ''}';
  // A loan with no title of its own is "the RM 200 I lent you".
  final plain = title.isEmpty || SplitBook.forPhrase(rec) != title;
  final overdue =
      isIsoDay(rec['dueDate']) && (b.daysUntil(rec['dueDate']) ?? 0) < 0;
  if (tone == RemindTone.other) {
    return appLang == 'ms'
        ? _english(name, a, plain ? null : title, overdue)
        : _malay(name, a, plain ? null : title, overdue);
  }
  final about = plain
      ? tr('the {a} I lent you', {'a': a})
      : tr('the {a} for {what}', {'a': a, 'what': title});
  final vars = {'name': name, 'about': about};
  return overdue
      ? tr(
          "Hi {name}, hope you're doing well. Just a small reminder about {about}. Whenever you can this week is great. Thank you!",
          vars,
        )
      : tr(
          "Hi {name}, hope you're doing well. Just a small reminder about {about}. No rush, whenever is easy for you. Thank you!",
          vars,
        );
}

/* These two stay in their own language whatever the app's is: they are
   written to the friend, not to the person using the app. */

String _malay(String name, String a, String? what, bool overdue) {
  final about = what == null
      ? '$a yang saya pinjamkan tu'
      : '$a untuk $what tu';
  return 'Hi $name, nak ingatkan sikit pasal $about. '
      '${overdue ? 'Kalau boleh minggu ni ya.' : 'Bila senang nanti boleh bayar ya.'} '
      'Terima kasih!';
}

String _english(String name, String a, String? what, bool overdue) {
  final about = what == null ? 'the $a I lent you' : 'the $a for $what';
  return "Hi $name, hope you're doing well. Just a small reminder about "
      '$about. '
      '${overdue ? 'Whenever you can this week is great.' : 'No rush, whenever is easy for you.'} '
      'Thank you!';
}
