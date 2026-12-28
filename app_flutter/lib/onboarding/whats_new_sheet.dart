// "What's new": one small card, once, the first time the app is opened
// after an update. It holds the newest release's notes only, so someone who
// skipped versions sees one card, not several. Never for a vault made on
// this version (VaultController marks it seen) or right after Welcome to
// Duitful 2.0, and nothing about it is counted or sent. To show a card for a
// later release: change [kWhatsNewId] and [whatsNewNotes], and keep the full
// list on duitful.app/changelog. A release without a card changes neither.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show SheetFrame, showDuitfulSheet;
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'welcome2_sheet.dart' show welcome2HasData;

/// Device-only: the id of the last card seen here.
const kWhatsNewKey = 'duitful.whatsNew';

/// The card this version carries.
const kWhatsNewId = '2.2.1';

final whatsNewLink = Uri.parse('https://duitful.app/changelog/');

/// Title and text of each change, two or three.
List<(String, String)> whatsNewNotes() => [
  (
    tr('Count only my share'),
    tr(
      'When you split a bill, your spending can show just your part. Friends\' repayments go back to your wallet, not your income. Off unless you turn it on. Thanks to Dins for the idea.',
    ),
  ),
  (
    tr('Where the money landed'),
    tr(
      'Mark paid asks which wallet a repayment went into, and you can change it later.',
    ),
  ),
  (
    tr('News after an update'),
    tr('This card shows once after an update, so you know what changed.'),
  ),
];

/// Not seen on this device yet, and there is something in the vault.
bool whatsNewDue(Json st, String stored) =>
    stored != kWhatsNewId && welcome2HasData(st);

Future<void> showWhatsNew(BuildContext context, {VoidCallback? onLink}) =>
    showDuitfulSheet<void>(context, (_) => WhatsNewSheet(onLink: onLink));

class WhatsNewSheet extends StatelessWidget {
  const WhatsNewSheet({super.key, this.onLink});

  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('whats-new'),
      title: tr('What\'s new'),
      closeKey: const Key('whats-new-close'),
      children: [
        for (final (title, text) in whatsNewNotes())
          Padding(
            padding: const EdgeInsets.only(top: 12, right: 4),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: DuitfulType.body(
                      c,
                      size: 15.5,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(text, style: DuitfulType.label(c, size: 14.4)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: DuitfulButton(
            key: const Key('whats-new-done'),
            big: true,
            label: tr('Got it'),
            onPressed: () {
              Haptics.light();
              Navigator.of(context).pop();
            },
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            key: const Key('whats-new-full'),
            onPressed: onLink,
            child: Text(tr('Read the full changelog')),
          ),
        ),
      ],
    );
  }
}
