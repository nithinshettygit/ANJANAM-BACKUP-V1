import 'package:ecommerce_app/presentation/widgets/product_description_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders Markdown headings, emphasis, and lists', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProductDescriptionMarkdown(
            data:
                '## Key Highlights\n\n**Made with care**\n\n- Plant-based\n- Handcrafted',
          ),
        ),
      ),
    );

    expect(find.text('Key Highlights'), findsOneWidget);
    expect(find.text('Made with care'), findsOneWidget);
    final boldText = tester.widget<Text>(find.text('Made with care'));
    expect(_containsBoldSpan(boldText.textSpan!), isTrue);
    expect(find.text('Plant-based'), findsOneWidget);
    expect(find.text('Handcrafted'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
  });

  testWidgets('keeps existing plain-text descriptions readable',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProductDescriptionMarkdown(
            data: 'A traditional herbal hair-care product.',
          ),
        ),
      ),
    );

    expect(
        find.text('A traditional herbal hair-care product.'), findsOneWidget);
  });
}

bool _containsBoldSpan(InlineSpan span) {
  if (span is! TextSpan) return false;
  return span.style?.fontWeight == FontWeight.w700 ||
      span.children?.any(_containsBoldSpan) == true;
}
