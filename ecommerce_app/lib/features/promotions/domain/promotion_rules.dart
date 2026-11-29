import 'package:ecommerce_app/features/cart/domain/entities/cart_item.dart';

enum PromotionDiscountType { percentage, fixed }

enum PromotionCommissionType { percentage, fixed }

class PromotionRule {
  final String id;
  final String code;
  final String? influencerId;
  final bool isActive;
  final DateTime? validFrom;
  final DateTime? validUntil;
  final PromotionDiscountType discountType;
  final double discountValue;
  final PromotionCommissionType commissionType;
  final double commissionValue;
  final Set<String> applicableProductIds;
  final double minimumOrderValue;
  final double? maximumDiscount;
  final int? usageLimit;
  final int? perUserUsageLimit;

  const PromotionRule({
    required this.id,
    required this.code,
    this.influencerId,
    required this.isActive,
    this.validFrom,
    this.validUntil,
    required this.discountType,
    required this.discountValue,
    required this.commissionType,
    required this.commissionValue,
    this.applicableProductIds = const <String>{},
    this.minimumOrderValue = 0,
    this.maximumDiscount,
    this.usageLimit,
    this.perUserUsageLimit,
  });

  factory PromotionRule.fromJson(Map<String, dynamic> json) {
    final rawCode =
        (json['code'] ?? json['coupon_code'] ?? '').toString().trim();
    final discountTypeRaw = (json['discount_type'] ?? 'percentage').toString();
    final commissionTypeRaw =
        (json['commission_type'] ?? 'percentage').toString();
    final applicableRaw = json['applicable_product_ids'];

    return PromotionRule(
      id: (json['id'] ?? '').toString(),
      code: rawCode,
      influencerId: (json['influencer_id'] ?? json['influencerId'])?.toString(),
      isActive: (json['is_active'] as bool?) ?? true,
      validFrom: DateTime.tryParse((json['valid_from'] ?? '').toString()),
      validUntil: DateTime.tryParse((json['valid_until'] ?? '').toString()),
      discountType: discountTypeRaw == 'fixed'
          ? PromotionDiscountType.fixed
          : PromotionDiscountType.percentage,
      discountValue: (json['discount_value'] as num?)?.toDouble() ??
          (json['discount_percent'] as num?)?.toDouble() ??
          0.0,
      commissionType: commissionTypeRaw == 'fixed'
          ? PromotionCommissionType.fixed
          : PromotionCommissionType.percentage,
      commissionValue: (json['commission_value'] as num?)?.toDouble() ?? 0.0,
      applicableProductIds: () {
        final value = applicableRaw is List ? applicableRaw : const <dynamic>[];
        final ids = <String>{};
        for (final item in value) {
          final id = item?.toString().trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        return ids;
      }(),
      minimumOrderValue:
          (json['minimum_order_value'] as num?)?.toDouble() ?? 0.0,
      maximumDiscount: (json['maximum_discount'] as num?)?.toDouble(),
      usageLimit: (json['usage_limit'] as num?)?.toInt(),
      perUserUsageLimit: (json['per_user_usage_limit'] as num?)?.toInt(),
    );
  }

  bool appliesToProduct(String productId) {
    return applicableProductIds.isEmpty ||
        applicableProductIds.contains(productId);
  }

  static DateTime startOfDate(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime endOfDate(DateTime value) =>
      DateTime(value.year, value.month, value.day, 23, 59, 59, 999, 999);

  static String? validateDateRange(DateTime? validFrom, DateTime? validUntil) {
    if (validFrom == null || validUntil == null) return null;
    if (startOfDate(validFrom).isAfter(startOfDate(validUntil))) {
      return 'Valid until must be on or after valid from.';
    }
    return null;
  }

  static String? validateBusinessRules(PromotionRule promotion) {
    if (promotion.code.trim().isEmpty) {
      return 'Promotion code is required.';
    }

    if (promotion.minimumOrderValue < 0) {
      return 'Minimum order value cannot be negative.';
    }

    if (promotion.maximumDiscount != null && promotion.maximumDiscount! < 0) {
      return 'Maximum discount cannot be negative.';
    }

    if (promotion.discountType == PromotionDiscountType.percentage &&
        (promotion.discountValue < 0 || promotion.discountValue > 100)) {
      return 'Percentage discount must be between 0 and 100.';
    }

    if (promotion.discountType == PromotionDiscountType.fixed &&
        promotion.discountValue < 0) {
      return 'Fixed discount cannot be negative.';
    }

    if (promotion.commissionType == PromotionCommissionType.percentage &&
        (promotion.commissionValue < 0 || promotion.commissionValue > 100)) {
      return 'Percentage commission must be between 0 and 100.';
    }

    if (promotion.commissionType == PromotionCommissionType.fixed &&
        promotion.commissionValue < 0) {
      return 'Fixed commission cannot be negative.';
    }

    final dateRangeError =
        validateDateRange(promotion.validFrom, promotion.validUntil);
    if (dateRangeError != null) {
      return dateRangeError;
    }

    if (promotion.usageLimit != null && promotion.usageLimit! <= 0) {
      return 'Usage limit must be greater than 0.';
    }

    if (promotion.perUserUsageLimit != null &&
        promotion.perUserUsageLimit! <= 0) {
      return 'Per-user limit must be greater than 0.';
    }

    return null;
  }

  static String? validateCodeUniqueness({
    required String code,
    required Iterable<String> existingCodes,
    String? ignoreId,
  }) {
    final normalized = code.trim();
    if (normalized.isEmpty) {
      return 'Promotion code is required.';
    }

    final normalizedCode = normalized.toUpperCase();
    for (final existingCode in existingCodes) {
      final candidate = existingCode.trim();
      if (candidate.isEmpty) continue;
      if (candidate.toUpperCase() == normalizedCode) {
        return 'A promotion with this code already exists.';
      }
    }

    return null;
  }
}

class PromotionValidationResult {
  final bool isApplicable;
  final String? promotionId;
  final String? influencerId;
  final String? errorMessage;
  final double eligibleAmountBeforeDiscount;
  final double discountAmount;
  final double customerPayableTotal;
  final double commissionAmount;
  final double customerDiscountPercent;

  const PromotionValidationResult({
    required this.isApplicable,
    this.promotionId,
    this.influencerId,
    this.errorMessage,
    this.eligibleAmountBeforeDiscount = 0,
    this.discountAmount = 0,
    this.customerPayableTotal = 0,
    this.commissionAmount = 0,
    this.customerDiscountPercent = 0,
  });

  const PromotionValidationResult.empty()
      : isApplicable = false,
        promotionId = null,
        influencerId = null,
        errorMessage = null,
        eligibleAmountBeforeDiscount = 0,
        discountAmount = 0,
        customerPayableTotal = 0,
        commissionAmount = 0,
        customerDiscountPercent = 0;

  factory PromotionValidationResult.invalid(String message) {
    return PromotionValidationResult(
      isApplicable: false,
      errorMessage: message,
    );
  }

  bool get hasError => errorMessage != null && errorMessage!.trim().isNotEmpty;
}

class PromotionCalculator {
  static PromotionValidationResult calculate({
    required PromotionRule promotion,
    required List<CartItem> cartItems,
    required int customerUsageCount,
    required int totalUsageCount,
    required DateTime now,
  }) {
    if (!promotion.isActive) {
      return PromotionValidationResult.invalid('This promotion is inactive.');
    }
    if (promotion.validFrom != null && promotion.validFrom!.isAfter(now)) {
      return PromotionValidationResult.invalid(
          'This promotion is not active yet.');
    }
    if (promotion.validUntil != null && promotion.validUntil!.isBefore(now)) {
      return PromotionValidationResult.invalid('This promotion has expired.');
    }
    if (promotion.usageLimit != null &&
        totalUsageCount >= promotion.usageLimit!) {
      return PromotionValidationResult.invalid(
          'Usage limit reached for this promotion.');
    }
    if (promotion.perUserUsageLimit != null &&
        customerUsageCount >= promotion.perUserUsageLimit!) {
      return PromotionValidationResult.invalid(
          'You already used this code the maximum number of times.');
    }

    final eligibleItems = cartItems.where((item) {
      return promotion.appliesToProduct(item.productId);
    }).toList();

    if (eligibleItems.isEmpty) {
      return PromotionValidationResult.invalid(
          'This code is not applicable to the products in your cart.');
    }

    final eligibleAmount = eligibleItems.fold<double>(
      0,
      (sum, item) => sum + item.lineTotal,
    );

    if (promotion.minimumOrderValue > 0 &&
        eligibleAmount < promotion.minimumOrderValue) {
      return PromotionValidationResult.invalid(
        'Minimum order value of ${promotion.minimumOrderValue.toStringAsFixed(0)} INR is required.',
      );
    }

    final discountAmount = _customerDiscountAmount(promotion, eligibleAmount);
    final commissionAmount = _commissionAmount(promotion, eligibleAmount);
    final customerDiscountPercent =
        promotion.discountType == PromotionDiscountType.percentage
            ? promotion.discountValue.toDouble()
            : (eligibleAmount > 0 ? (discountAmount / eligibleAmount) * 100 : 0)
                .toDouble();

    return PromotionValidationResult(
      isApplicable: true,
      promotionId: promotion.id,
      influencerId: promotion.influencerId,
      eligibleAmountBeforeDiscount: eligibleAmount,
      discountAmount: discountAmount,
      customerPayableTotal: eligibleAmount - discountAmount,
      commissionAmount: commissionAmount,
      customerDiscountPercent: customerDiscountPercent,
    );
  }

  static double _customerDiscountAmount(
      PromotionRule promotion, double eligibleAmount) {
    if (eligibleAmount <= 0) return 0;
    switch (promotion.discountType) {
      case PromotionDiscountType.percentage:
        final computed = eligibleAmount * (promotion.discountValue / 100.0);
        if (promotion.maximumDiscount != null &&
            promotion.maximumDiscount! > 0) {
          return computed > promotion.maximumDiscount!
              ? promotion.maximumDiscount! > eligibleAmount
                  ? eligibleAmount
                  : promotion.maximumDiscount!
              : computed > eligibleAmount
                  ? eligibleAmount
                  : computed;
        }
        return computed > eligibleAmount ? eligibleAmount : computed;
      case PromotionDiscountType.fixed:
        return promotion.discountValue > eligibleAmount
            ? eligibleAmount
            : promotion.discountValue;
    }
  }

  static double _commissionAmount(
      PromotionRule promotion, double eligibleAmount) {
    if (eligibleAmount <= 0) return 0;
    switch (promotion.commissionType) {
      case PromotionCommissionType.percentage:
        return eligibleAmount * (promotion.commissionValue / 100.0);
      case PromotionCommissionType.fixed:
        return promotion.commissionValue > eligibleAmount
            ? eligibleAmount
            : promotion.commissionValue;
    }
  }
}
