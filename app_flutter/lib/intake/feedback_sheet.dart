/// Settings > Send feedback. What the person writes is cleaned on the phone
/// (scrub.dart) and shown as it will be sent; only that text goes, with the
/// app version and the kind of phone. No name, no email, no account: a reply
/// needs the email button instead.
library;

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart' show Json;
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'intake.dart';
import 'scrub.dart';

/// True when feedback was sent.
Future<bool?> showFeedbackSheet(
  BuildContext context, {
  required Intake intake,
  required Json state,
}) => showDuitfulSheet<bool>(
  context,
  (_) => FeedbackSheet(intake: intake, known: knownPrivate(state)),
);

class FeedbackSheet extends StatefulWidget {
  const FeedbackSheet({super.key, required this.intake, required this.known});

  final Intake intake;
  final List<String> known;

  @override
  State<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<FeedbackSheet> {
  final _text = TextEditingController();
  String _topic = 'bug';
  String _clean = '';
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(_read);
  }

  void _read() {
    final next = scrubFeedback(_text.text, known: widget.known);
    if (next != _clean) setState(() => _clean = next);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final ok = await widget.intake.sendFeedback(topic: _topic, text: _clean);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final ready = _clean.length >= 3 && !_busy;
    return SheetFrame(
      title: tr('Send feedback'),
      closeKey: const Key('feedback-close'),
      children: [
        FieldLabel(tr("What's it about?")),
        ChoiceField(
          key: const Key('feedback-topic'),
          value: _topic,
          options: [
            Choice('bug', tr('Something is wrong')),
            Choice('idea', tr('An idea')),
            Choice('question', tr('A question')),
          ],
          onChanged: (v) => setState(() => _topic = v),
        ),
        const SizedBox(height: 12),
        FieldLabel(tr('Tell me what happened')),
        TextField(
          key: const Key('feedback-text'),
          controller: _text,
          minLines: 4,
          maxLines: 8,
          maxLength: 1500,
          decoration: fieldBox(
            c,
            hint: tr('What did you do, and what did you expect?'),
          ),
        ),
        const SizedBox(height: 12),
        FieldLabel(tr("What we'll get")),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: DuitfulRadii.smAll,
          ),
          child: Text(
            _clean.isEmpty ? '…' : _clean,
            key: const Key('feedback-clean'),
            style: DuitfulType.body(c, size: 14.4),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Amounts, numbers, names and entry text are taken out on this phone. Only this text, the app version and the kind of phone are sent, so I can\'t write back. For a reply, use email.',
          ),
          style: DuitfulType.label(c),
        ),
        if (_failed) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              tr("Couldn't send. Check your connection and try again."),
              key: const Key('feedback-failed'),
              style: DuitfulType.body(c, size: 14.4).copyWith(color: c.danger),
            ),
          ),
        ],
        const SizedBox(height: 16),
        DuitfulButton(
          key: const Key('feedback-send'),
          label: tr('Send feedback'),
          busy: _busy,
          onPressed: ready ? _send : null,
        ),
      ],
    );
  }
}
