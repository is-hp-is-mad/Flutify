import 'package:flutter/material.dart';

class DownloadsCover extends StatelessWidget {
  const DownloadsCover({super.key, this.size});

  final double? size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.tertiary],
        ),
      ),
      child: FractionallySizedBox(
        widthFactor: 0.55,
        heightFactor: 0.55,
        child: FittedBox(
          child: Icon(Icons.download_rounded, color: colors.onPrimary),
        ),
      ),
    );
  }
}
