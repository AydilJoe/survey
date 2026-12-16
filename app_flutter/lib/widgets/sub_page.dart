import 'package:material_ui/material_ui.dart';

import 'tab_bits.dart';
import 'glyphs.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../i18n.dart';

/// A page under Home (All entries, Reports): Back and the page's title over
/// one phone column. The system Back goes back too.
class SubPage extends StatelessWidget {
  const SubPage({
    super.key,
    required this.title,
    required this.children,
    this.controller,
  });

  final String title;
  final List<Widget> children;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              controller: controller,
              padding: EdgeInsets.fromLTRB(12, 4, 12, 32 + bottom),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('sub-page-back'),
                        tooltip: tr('Back'),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: uiIcon(
                          c,
                          Glyph.back,
                          Icons.arrow_back,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: c.classic
                                ? DuitfulType.wordmark(c)
                                      .copyWith(fontSize: 22, height: 1.2)
                                : DuitfulType.title(c).copyWith(
                                    fontSize: 26,
                                    height: 1.15,
                                    letterSpacing: -0.5,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet link-like button: "All entries", "Reports", "Clear search".
class LinkButton extends StatelessWidget {
  const LinkButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.brandInk,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: Text(
        label,
        style: DuitfulType.label(
          c,
          size: 14,
          weight: FontWeight.w600,
          color: c.brandInk,
        ),
      ),
    );
  }
}
