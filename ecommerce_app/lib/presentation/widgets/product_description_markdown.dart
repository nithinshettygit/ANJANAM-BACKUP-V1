import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

class ProductDescriptionMarkdown extends StatelessWidget {
  const ProductDescriptionMarkdown({
    super.key,
    required this.data,
  });

  final String data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;

    return MarkdownBody(
      data: data,
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: textTheme.bodyLarge?.copyWith(height: 1.55),
        h1: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        h2: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        h3: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        strong: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
        blockSpacing: 12,
      ),
    );
  }
}
