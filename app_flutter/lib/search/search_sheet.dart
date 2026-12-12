/// Universal search (#search-dialog, app/search.js): a full-screen sheet
/// with the box, the scope pills (All, Entries, Debts, Goals & pools, In
/// the app) and the groups searchView builds. A pick closes the sheet and
/// hands its SearchAct back to the shell; a recent search goes back in the
/// box. Runs over the open vault in memory; nothing leaves the phone.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../widgets/tab_bits.dart';

import '../data/search.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import '../i18n.dart';

/// The scopes, as the web's data-search-scope pills.
List<(String, String)> get kSearchScopes => [
  ('all', tr('All')),
  ('entries', tr('Entries')),
  ('debts', tr('Debts')),
  ('goals', tr('Goals & pools')),
  ('app', tr('In the app')),
];

Future<SearchAct?> showSearchSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required VoidCallback onChanged,
}) => Navigator.of(context).push<SearchAct>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => SearchSheet(state: state, now: now, onChanged: onChanged),
  ),
);

class SearchSheet extends StatefulWidget {
  const SearchSheet({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
  });

  final DuitfulState state;
  final DateTime now;

  /// Saves the vault (the recent searches live in it).
  final VoidCallback onChanged;

  @override
  State<SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<SearchSheet> {
  final _box = TextEditingController();
  final _focus = FocusNode();
  String _scope = 'all';
  String _query = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _box.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _debounce?.cancel();
    // The web waits 80ms so a fast typist isn't searched per letter.
    _debounce = Timer(const Duration(milliseconds: 80), () {
      if (mounted) setState(() => _query = v);
    });
  }

  void _setQuery(String q) {
    _debounce?.cancel();
    _box.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    setState(() => _query = q);
    _focus.requestFocus();
  }

  void _pick(SearchAct act) {
    if (act is SearchUseRecent) {
      _setQuery(act.query);
      return;
    }
    if (_box.text.trim().isNotEmpty) {
      rememberSearch(widget.state.raw, _box.text);
      widget.onChanged();
    }
    Navigator.of(context).pop(act);
  }

  void _forget() {
    forgetSearches(widget.state.raw);
    widget.onChanged();
    setState(() {});
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final view = searchView(widget.state.raw, _query, _scope, widget.now);
    var n = 0;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('search-back'),
                        tooltip: tr('Close search'),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: uiIcon(
                          c,
                          Glyph.back,
                          Icons.arrow_back,
                          color: c.text,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('search-input'),
                          controller: _box,
                          focusNode: _focus,
                          autofocus: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.search,
                          style: DuitfulType.body(c),
                          decoration: InputDecoration(
                            hintText: tr('Search entries, debts, settings…'),
                            isDense: true,
                            prefixIcon: Padding(
                              padding: const EdgeInsets.all(10),
                              child: GlyphIcon(
                                Glyph.search,
                                size: 20,
                                color: c.muted,
                              ),
                            ),
                            prefixIconConstraints: const BoxConstraints(),
                            suffixIcon: _box.text.isEmpty
                                ? null
                                : IconButton(
                                    key: const Key('search-clear'),
                                    tooltip: tr('Clear search'),
                                    onPressed: () => _setQuery(''),
                                    icon: uiIcon(
                                      c,
                                      Glyph.close,
                                      Icons.close,
                                      color: c.muted,
                                    ),
                                  ),
                          ),
                          onChanged: (v) {
                            setState(() {}); // the ✕ shows or hides
                            _typed(v);
                          },
                          onSubmitted: (v) {
                            _debounce?.cancel();
                            final now = searchView(
                              widget.state.raw,
                              v,
                              _scope,
                              widget.now,
                            );
                            final first = [
                              for (final g in now.groups) ...g.rows,
                            ].firstOrNull;
                            if (first != null) {
                              _pick(first.act);
                            } else {
                              setState(() => _query = v);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final (v, label) in kSearchScopes)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: Key('search-scope-$v'),
                            label: Text(label),
                            selected: _scope == v,
                            showCheckmark: false,
                            onSelected: (_) {
                              setState(() => _scope = v);
                              _focus.requestFocus();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                // #search-status: said, not shown.
                Semantics(
                  key: const Key('search-status'),
                  liveRegion: true,
                  label: view.status,
                  child: const SizedBox.shrink(),
                ),
                Expanded(
                  child: ListView(
                    key: const Key('search-results'),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      for (final g in view.groups) ...[
                        if (g.title.isNotEmpty)
                          _GroupHead(group: g, onClear: _forget),
                        for (final r in g.rows)
                          _Row(
                            key: Key('search-opt-${n++}'),
                            row: r,
                            words: view.words,
                            onTap: () => _pick(r.act),
                          ),
                        const SizedBox(height: 8),
                      ],
                      if (view.empty.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                          child: Text(
                            view.empty,
                            key: const Key('search-empty'),
                            style: DuitfulType.label(c, size: 14),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead({required this.group, required this.onClear});

  final SearchGroup group;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 2),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                group.title,
                style: DuitfulType.label(
                  c,
                  size: 12.5,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (group.total.isNotEmpty)
            Text(
              group.total,
              key: const Key('search-group-total'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          if (group.clear)
            TextButton(
              key: const Key('search-forget'),
              onPressed: onClear,
              style: TextButton.styleFrom(minimumSize: const Size(44, 36)),
              child: Text(
                tr('Clear'),
                style: DuitfulType.label(
                  c,
                  weight: FontWeight.w600,
                  color: c.brandInk,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.row,
    required this.words,
    required this.onTap,
  });

  final SearchRow row;
  final List<String> words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    TextSpan marked(String text, TextStyle style) => TextSpan(
      style: style,
      children: [
        for (final (piece, hit) in searchMark(text, words))
          TextSpan(
            text: piece,
            style: hit
                ? TextStyle(
                    fontWeight: FontWeight.w600,
                    backgroundColor: DuitfulColors.tint(c.accent3, 0.28),
                  )
                : null,
          ),
      ],
    );
    final mainStyle = row.more
        ? DuitfulType.label(
            c,
            size: 14,
            weight: FontWeight.w600,
            color: c.brandInk,
          )
        : DuitfulType.body(c, size: 15.2);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: DuitfulRadii.mdAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(marked(row.main, mainStyle)),
                      if (row.sub.isNotEmpty)
                        Text.rich(marked(row.sub, DuitfulType.label(c))),
                    ],
                  ),
                ),
                if (row.amount.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Text(
                    row.amount,
                    style: DuitfulType.figure(
                      c,
                      color: row.gain ? c.gain : c.text,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
