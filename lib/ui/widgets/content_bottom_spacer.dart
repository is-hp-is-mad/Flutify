import 'package:flutter/material.dart';

/// Trailing space at the end of scrolling pages (a Sliver).
///
/// On mobile the frosted-glass navigation bar and floating mini player sit on
/// top of the content (Scaffold.extendBody); their total height comes down via
/// MediaQuery's bottom padding. On desktop that value is 0 and only the base
/// spacing remains.
class ContentBottomSpacer extends StatelessWidget {
  const ContentBottomSpacer({super.key});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 32),
    );
  }
}
