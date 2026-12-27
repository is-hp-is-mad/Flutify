import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/native_glass.dart';

class IosGlassNavigation extends StatelessWidget {
  const IosGlassNavigation({
    super.key,
    required this.index,
    required this.onSelected,
  });

  final int index;
  final ValueChanged<int> onSelected;

  static List<(String, IconData, IconData)> itemsFor(BuildContext context) {
    final labels = context.l10n;
    return [
      (labels.navHome, CupertinoIcons.house, CupertinoIcons.house_fill),
      (labels.navSearch, CupertinoIcons.search, CupertinoIcons.search),
      (
        labels.navLibrary,
        CupertinoIcons.music_albums,
        CupertinoIcons.music_albums_fill,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final items = itemsFor(context);
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(
      context.tokens.squareCorners ? 10 : 32,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.paddingOf(context).bottom + 12,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: NativeGlass(
            borderRadius: radius,
            child: Container(
              height: 64,
              padding: const EdgeInsets.all(5),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedAlign(
                    duration: context.motion(const Duration(milliseconds: 260)),
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional(index - 1.0, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / items.length,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          color: colors.onSurface.withValues(alpha: 0.10),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (i, item) in items.indexed)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: index == i,
                            child: CupertinoButton(
                              padding: EdgeInsets.zero,
                              onPressed: () => onSelected(i),
                              child: SizedBox.expand(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      index == i ? item.$3 : item.$2,
                                      size: 23,
                                      color: index == i
                                          ? colors.primary
                                          : colors.onSurface,
                                    ),
                                    const SizedBox(height: 2),
                                    Flexible(
                                      child: Text(
                                        item.$1,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: index == i
                                              ? colors.primary
                                              : colors.onSurface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
