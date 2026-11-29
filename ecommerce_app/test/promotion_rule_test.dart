import 'package:ecommerce_app/features/cart/domain/entities/cart_item.dart';
import 'package:ecommerce_app/features/promotions/domain/promotion_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CartItem item(String id, double price, {int quantity = 1}) => CartItem(
        productId: id,
        title: 'Item $id',
        imageUrls: const [],
        unitPrice: price,
        currency: 'INR',
        quantity: quantity,
      );

  group('PromotionRules', () {
    test('normal order without coupon keeps total unchanged', () {
      const result = PromotionValidationResult.empty();

      expect(result.isApplicable, isFalse);
      expect(result.discountAmount, 0.0);
      expect(result.commissionAmount, 0.0);
      expect(result.customerPayableTotal, 0.0);
    });

    test(
        'valid percentage coupon applies commission on eligible subtotal before discount',
        () {
      final promotion = PromotionRule(
        id: 'promo-1',
        code: 'ANJAM10',
        influencerId: 'infl-1',
        isActive: true,
        validFrom: DateTime.now().subtract(const Duration(days: 1)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-1', 1000)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: DateTime.now(),
      );

      expect(result.isApplicable, isTrue);
      expect(result.eligibleAmountBeforeDiscount, 1000.0);
      expect(result.discountAmount, 100.0);
      expect(result.customerPayableTotal, 900.0);
      expect(result.commissionAmount, 50.0);
      expect(result.customerDiscountPercent, 10.0);
    });

    test('invalid code is rejected', () {
      final promotion = PromotionRule(
        id: 'promo-2',
        code: 'ANJAM10',
        influencerId: 'infl-1',
        isActive: true,
        validFrom: DateTime.now().subtract(const Duration(days: 1)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-2', 1000)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: DateTime.now(),
      );

      expect(result.isApplicable, isFalse);
      expect(result.errorMessage, contains('not applicable'));
    });

    test('eligible-only items are used for percentage discount math', () {
      final promotion = PromotionRule(
        id: 'promo-3',
        code: 'ELIGIBLE5',
        influencerId: 'infl-1',
        isActive: true,
        validFrom: DateTime.now().subtract(const Duration(days: 1)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-1', 600), item('p-2', 500)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: DateTime.now(),
      );

      expect(result.isApplicable, isTrue);
      expect(result.eligibleAmountBeforeDiscount, 600.0);
      expect(result.discountAmount, 60.0);
      expect(result.customerPayableTotal, 540.0);
      expect(result.commissionAmount, 30.0);
    });

    test('maximum discount is enforced for percentage promo', () {
      final promotion = PromotionRule(
        id: 'promo-4',
        code: 'MAX10',
        influencerId: 'infl-1',
        isActive: true,
        validFrom: DateTime.now().subtract(const Duration(days: 1)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 25,
        maximumDiscount: 50,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-1', 400)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: DateTime.now(),
      );

      expect(result.discountAmount, 50.0);
      expect(result.customerPayableTotal, 350.0);
    });

    test('percentage discount never exceeds eligible subtotal', () {
      final promotion = PromotionRule(
        id: 'promo-5',
        code: 'OVER100',
        isActive: true,
        validFrom: DateTime.now().subtract(const Duration(days: 1)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 150,
        maximumDiscount: 1000,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-1', 400)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: DateTime.now(),
      );

      expect(result.discountAmount, 400.0);
      expect(result.customerPayableTotal, 0.0);
      expect(result.commissionAmount, 20.0);
    });

    test('publishing invalid promotion rules is rejected', () {
      final invalidPercentage = PromotionRule(
        id: 'promo-invalid-1',
        code: 'BAD',
        isActive: true,
        validFrom: DateTime.now().add(const Duration(days: 2)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 120,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 10,
      );

      expect(
        PromotionRule.validateBusinessRules(invalidPercentage),
        contains('Percentage discount must be between 0 and 100'),
      );

      final invalidDateRange = PromotionRule(
        id: 'promo-invalid-2',
        code: 'DATEBAD',
        isActive: true,
        validFrom: DateTime.now().add(const Duration(days: 5)),
        validUntil: DateTime.now().add(const Duration(days: 1)),
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
      );

      expect(
        PromotionRule.validateBusinessRules(invalidDateRange),
        contains('Valid until must be on or after valid from'),
      );
    });

    test('end date is normalized to the final microsecond of that day', () {
      final date = DateTime(2026, 11, 6);

      expect(
        PromotionRule.endOfDate(date),
        DateTime(2026, 11, 6, 23, 59, 59, 999, 999),
      );
    });

    test('a promotion may start and end on the same calendar date', () {
      final promotion = PromotionRule(
        id: 'promo-same-day',
        code: 'SAME-DAY',
        isActive: true,
        validFrom: DateTime(2026, 11, 6, 23, 0),
        validUntil: DateTime(2026, 11, 6, 1, 0),
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
      );

      expect(PromotionRule.validateBusinessRules(promotion), isNull);
    });

    test('promotion is valid through the final instant of its end date', () {
      final validUntil = PromotionRule.endOfDate(DateTime(2026, 11, 6));
      final promotion = PromotionRule(
        id: 'promo-end-of-day',
        code: 'END-OF-DAY',
        isActive: true,
        validFrom: DateTime(2026, 11, 6),
        validUntil: validUntil,
        discountType: PromotionDiscountType.percentage,
        discountValue: 10,
        commissionType: PromotionCommissionType.percentage,
        commissionValue: 5,
        applicableProductIds: {'p-1'},
      );

      final result = PromotionCalculator.calculate(
        promotion: promotion,
        cartItems: [item('p-1', 100)],
        customerUsageCount: 0,
        totalUsageCount: 0,
        now: validUntil,
      );

      expect(result.isApplicable, isTrue);
    });

    test('duplicate code is rejected even when casing differs', () {
      final error = PromotionRule.validateCodeUniqueness(
        code: 'save10',
        existingCodes: const ['SAVE10', 'welcome20'],
      );

      expect(error, contains('already exists'));
    });
  });
}
