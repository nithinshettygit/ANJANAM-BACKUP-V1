import 'package:ecommerce_app/admin/pages/admin_promotions_page.dart';
import 'package:ecommerce_app/core/supabase/supabase_client_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('add promotion button opens the creation form', (tester) async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(home: AdminPromotionsPage()),
      ),
    );
    for (var i = 0;
        i < 20 && find.byTooltip('Add promotion').evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.byTooltip('Add promotion'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Add promotion'), findsOneWidget);
    expect(find.text('Discount value'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
