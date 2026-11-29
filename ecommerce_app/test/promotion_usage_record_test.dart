import 'package:ecommerce_app/features/promotions/data/services/promotion_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps promotion usage details returned by Supabase', () {
    final usage = PromotionUsageRecord.fromJson({
      'order_id': 'order-1',
      'user_id': 'user-1',
      'customer_name': 'Customer One',
      'customer_email': 'customer@example.com',
      'order_created_at': '2026-10-01T10:00:00Z',
      'order_status': 'delivered',
      'payment_status': 'paid',
      'payment_method': 'razorpay',
      'discount_amount': '25.50',
      'commission_amount': 10,
      'payout_eligible': true,
    });

    expect(usage.orderId, 'order-1');
    expect(usage.userId, 'user-1');
    expect(usage.customerName, 'Customer One');
    expect(usage.customerEmail, 'customer@example.com');
    expect(usage.discountAmount, 25.5);
    expect(usage.commissionAmount, 10);
    expect(usage.payoutEligible, isTrue);
  });

  test('allows missing optional customer data and payout flag', () {
    final usage = PromotionUsageRecord.fromJson({
      'order_id': 'order-2',
      'user_id': 'user-2',
      'order_created_at': '2026-10-02T10:00:00Z',
      'discount_amount': 0,
      'commission_amount': null,
    });

    expect(usage.customerEmail, isNull);
    expect(usage.commissionAmount, 0);
    expect(usage.payoutEligible, isFalse);
  });
}
