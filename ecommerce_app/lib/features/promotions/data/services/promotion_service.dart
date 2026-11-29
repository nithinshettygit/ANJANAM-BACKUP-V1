import 'package:ecommerce_app/core/supabase/supabase_service_base.dart';
import 'package:ecommerce_app/features/cart/domain/entities/cart_item.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

import '../../domain/promotion_rules.dart';

class PromotionUsageRecord {
  final String orderId;
  final String userId;
  final String customerName;
  final String? customerEmail;
  final DateTime orderCreatedAt;
  final String orderStatus;
  final String paymentStatus;
  final String paymentMethod;
  final double discountAmount;
  final double commissionAmount;
  final bool payoutEligible;

  const PromotionUsageRecord({
    required this.orderId,
    required this.userId,
    required this.customerName,
    required this.customerEmail,
    required this.orderCreatedAt,
    required this.orderStatus,
    required this.paymentStatus,
    required this.paymentMethod,
    required this.discountAmount,
    required this.commissionAmount,
    required this.payoutEligible,
  });

  factory PromotionUsageRecord.fromJson(Map<String, dynamic> json) {
    double amount(String key) {
      final value = json[key];
      if (value == null) return 0;
      if (value is num) return value.toDouble();
      final parsed = double.tryParse(value.toString());
      if (parsed == null) {
        throw FormatException('Invalid $key in promotion usage response.');
      }
      return parsed;
    }

    final email = json['customer_email']?.toString().trim();
    final orderCreatedAt =
        DateTime.tryParse((json['order_created_at'] ?? '').toString());
    if (orderCreatedAt == null) {
      throw const FormatException(
        'Invalid order_created_at in promotion usage response.',
      );
    }

    return PromotionUsageRecord(
      orderId: (json['order_id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      customerName: (json['customer_name'] ?? '').toString().trim(),
      customerEmail: email == null || email.isEmpty ? null : email,
      orderCreatedAt: orderCreatedAt,
      orderStatus: (json['order_status'] ?? '').toString(),
      paymentStatus: (json['payment_status'] ?? '').toString(),
      paymentMethod: (json['payment_method'] ?? '').toString(),
      discountAmount: amount('discount_amount'),
      commissionAmount: amount('commission_amount'),
      payoutEligible: json['payout_eligible'] == true,
    );
  }
}

class PromotionService extends SupabaseServiceBase {
  PromotionService(super.client);

  Future<void> _requireAdminAccess() async {
    await requireAdminAccess();
  }

  Future<void> _logAdminActivity({
    required String action,
    required String entity,
    required String entityId,
    String? message,
  }) async {
    final adminId = client.auth.currentUser?.id;
    if (adminId == null) return;

    try {
      await client.from('admin_logs').insert({
        'admin_id': adminId,
        'action': action,
        'entity': entity,
        'entity_id': entityId,
        if (message != null && message.trim().isNotEmpty) 'message': message,
      });
    } catch (_) {
      // Logging must never break the primary promotion flow.
    }
  }

  Future<List<PromotionRule>> fetchPromotions() async {
    await _requireAdminAccess();
    final rows = await client
        .from('promotions')
        .select()
        .order('created_at', ascending: false);
    return (rows as List)
        .map((row) =>
            PromotionRule.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<Map<String, int>> fetchPromotionUsageCounts() async {
    await _requireAdminAccess();
    final rows = await client.rpc('admin_promotion_usage_counts');
    final counts = <String, int>{};
    for (final row in rows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final promotionId = map['promotion_id']?.toString();
      if (promotionId == null || promotionId.isEmpty) continue;
      final count = map['usage_count'];
      counts[promotionId] = count is num
          ? count.toInt()
          : int.tryParse(count?.toString() ?? '') ?? 0;
    }
    return counts;
  }

  Future<List<PromotionUsageRecord>> fetchPromotionUsageDetails(
    String promotionId,
  ) async {
    await _requireAdminAccess();
    final rows = await client.rpc(
      'admin_promotion_usage_details',
      params: {'p_promotion_id': promotionId},
    );
    return (rows as List)
        .map((row) => PromotionUsageRecord.fromJson(
              Map<String, dynamic>.from(row as Map),
            ))
        .toList();
  }

  Future<void> _validatePromotionDraft(PromotionRule draft) async {
    final validationError = PromotionRule.validateBusinessRules(draft);
    if (validationError != null) {
      throw FormatException(validationError);
    }

    final existingRows = await client.from('promotions').select('id, code');
    final existingCodes = <String>[];
    for (final row in existingRows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final rowId = (map['id'] ?? '').toString();
      final code = (map['code'] ?? '').toString();
      if (rowId == draft.id) continue;
      if (code.trim().isNotEmpty) existingCodes.add(code);
    }

    final duplicateCodeError = PromotionRule.validateCodeUniqueness(
      code: draft.code,
      existingCodes: existingCodes,
    );
    if (duplicateCodeError != null) {
      throw FormatException(duplicateCodeError);
    }

    if (draft.influencerId != null && draft.influencerId!.trim().isNotEmpty) {
      final influencerRows = await client
          .from('influencers')
          .select('id, status')
          .eq('id', draft.influencerId!)
          .maybeSingle();

      final influencerStatus = (influencerRows?['status'] ?? '').toString();
      if (influencerRows == null ||
          influencerStatus.toLowerCase() != 'active') {
        throw const FormatException(
          'Selected influencer is inactive or does not exist.',
        );
      }
    }

    final productIds = draft.applicableProductIds
        .map((productId) => productId.trim())
        .where((productId) => productId.isNotEmpty)
        .toList();
    if (productIds.isNotEmpty) {
      final productRows =
          await client.from('products').select('id').inFilter('id', productIds);
      final validProductIds = (productRows as List)
          .map((row) =>
              (Map<String, dynamic>.from(row as Map)['id'] ?? '').toString())
          .where((productId) => productId.isNotEmpty)
          .toSet();

      final missingProductIds = productIds.where(
        (productId) => !validProductIds.contains(productId),
      );
      if (missingProductIds.isNotEmpty) {
        throw FormatException(
          'Some product IDs are invalid: ${missingProductIds.take(3).join(', ')}',
        );
      }
    }
  }

  Future<void> savePromotion({
    required String code,
    String? influencerId,
    required PromotionDiscountType discountType,
    required double discountValue,
    required PromotionCommissionType commissionType,
    required double commissionValue,
    double minimumOrderValue = 0,
    double? maximumDiscount,
    int? usageLimit,
    int? perUserUsageLimit,
    DateTime? validFrom,
    DateTime? validUntil,
    List<String>? applicableProductIds,
    bool isActive = true,
  }) async {
    await _requireAdminAccess();
    final normalizedCode = code.trim();
    final sanitizedInfluencerId =
        influencerId?.trim().isNotEmpty == true ? influencerId!.trim() : null;
    final sanitizedProductIds = (applicableProductIds ?? const <String>[])
        .map((productId) => productId.trim())
        .where((productId) => productId.isNotEmpty)
        .toSet()
        .toList();
    final normalizedValidFrom =
        validFrom == null ? null : PromotionRule.startOfDate(validFrom);
    final normalizedValidUntil =
        validUntil == null ? null : PromotionRule.endOfDate(validUntil);

    final draft = PromotionRule(
      id: 'draft',
      code: normalizedCode,
      influencerId: sanitizedInfluencerId,
      isActive: isActive,
      validFrom: normalizedValidFrom,
      validUntil: normalizedValidUntil,
      discountType: discountType,
      discountValue: discountValue,
      commissionType: commissionType,
      commissionValue: commissionValue,
      applicableProductIds: sanitizedProductIds.toSet(),
      minimumOrderValue: minimumOrderValue,
      maximumDiscount: maximumDiscount,
      usageLimit: usageLimit,
      perUserUsageLimit: perUserUsageLimit,
    );

    await _validatePromotionDraft(draft);

    final payload = <String, dynamic>{
      'code': normalizedCode.toUpperCase(),
      'influencer_id': sanitizedInfluencerId,
      'discount_type': discountType.name,
      'discount_value': discountValue,
      'commission_type': commissionType.name,
      'commission_value': commissionValue,
      'applicable_product_ids': sanitizedProductIds,
      'minimum_order_value': minimumOrderValue,
      'maximum_discount': maximumDiscount,
      'usage_limit': usageLimit,
      'per_user_usage_limit': perUserUsageLimit,
      'valid_from': normalizedValidFrom?.toUtc().toIso8601String(),
      'valid_until': normalizedValidUntil?.toUtc().toIso8601String(),
      'is_active': isActive,
    };

    final inserted =
        await client.from('promotions').insert(payload).select('id').single();
    final createdId = (inserted['id'] ?? '').toString();
    if (createdId.isNotEmpty) {
      await _logAdminActivity(
        action: 'promotion_created',
        entity: 'promotion',
        entityId: createdId,
        message: 'Created promotion ${normalizedCode.toUpperCase()}',
      );
    }
  }

  Future<void> updatePromotion({
    required String id,
    required String code,
    String? influencerId,
    required PromotionDiscountType discountType,
    required double discountValue,
    required PromotionCommissionType commissionType,
    required double commissionValue,
    double minimumOrderValue = 0,
    double? maximumDiscount,
    int? usageLimit,
    int? perUserUsageLimit,
    DateTime? validFrom,
    DateTime? validUntil,
    List<String>? applicableProductIds,
    bool isActive = true,
  }) async {
    await _requireAdminAccess();
    final normalizedCode = code.trim();
    if (normalizedCode.isEmpty) {
      throw const FormatException('Promotion code is required.');
    }

    final sanitizedInfluencerId =
        influencerId?.trim().isNotEmpty == true ? influencerId!.trim() : null;
    final sanitizedProductIds = (applicableProductIds ?? const <String>[])
        .map((productId) => productId.trim())
        .where((productId) => productId.isNotEmpty)
        .toSet()
        .toList();
    final normalizedValidFrom =
        validFrom == null ? null : PromotionRule.startOfDate(validFrom);
    final normalizedValidUntil =
        validUntil == null ? null : PromotionRule.endOfDate(validUntil);

    final draft = PromotionRule(
      id: id,
      code: normalizedCode,
      influencerId: sanitizedInfluencerId,
      isActive: isActive,
      validFrom: normalizedValidFrom,
      validUntil: normalizedValidUntil,
      discountType: discountType,
      discountValue: discountValue,
      commissionType: commissionType,
      commissionValue: commissionValue,
      applicableProductIds: sanitizedProductIds.toSet(),
      minimumOrderValue: minimumOrderValue,
      maximumDiscount: maximumDiscount,
      usageLimit: usageLimit,
      perUserUsageLimit: perUserUsageLimit,
    );

    await _validatePromotionDraft(draft);

    final payload = <String, dynamic>{
      'code': normalizedCode.toUpperCase(),
      'influencer_id': sanitizedInfluencerId,
      'discount_type': discountType.name,
      'discount_value': discountValue,
      'commission_type': commissionType.name,
      'commission_value': commissionValue,
      'applicable_product_ids': sanitizedProductIds,
      'minimum_order_value': minimumOrderValue,
      'maximum_discount': maximumDiscount,
      'usage_limit': usageLimit,
      'per_user_usage_limit': perUserUsageLimit,
      'valid_from': normalizedValidFrom?.toUtc().toIso8601String(),
      'valid_until': normalizedValidUntil?.toUtc().toIso8601String(),
      'is_active': isActive,
    };

    final updated = await client
        .from('promotions')
        .update(payload)
        .eq('id', id)
        .select('id')
        .single();
    final updatedId = (updated['id'] ?? id).toString();
    await _logAdminActivity(
      action: 'promotion_updated',
      entity: 'promotion',
      entityId: updatedId,
      message: 'Updated promotion ${normalizedCode.toUpperCase()}',
    );
  }

  Future<void> deletePromotion(String id) async {
    await _requireAdminAccess();
    await client.from('promotions').delete().eq('id', id);
    await _logAdminActivity(
      action: 'promotion_deleted',
      entity: 'promotion',
      entityId: id,
      message: 'Deleted promotion $id',
    );
  }

  Future<PromotionValidationResult> validateCode({
    required String code,
    required List<CartItem> items,
  }) async {
    final normalized = code.trim();
    if (normalized.isEmpty) {
      return PromotionValidationResult.invalid('Enter a promotion code.');
    }

    try {
      final response = await client.rpc(
        'preview_promotion_code',
        params: <String, dynamic>{
          'p_code': normalized,
          'p_items': items
              .map((item) => <String, dynamic>{
                    'product_id': item.productId,
                    if (item.variantId?.trim().isNotEmpty == true)
                      'variant_id': item.variantId,
                    'quantity': item.quantity,
                  })
              .toList(),
        },
      );
      if (response is! Map) {
        return PromotionValidationResult.invalid(
            'Promotion validation failed. Please try again.');
      }
      final row = Map<String, dynamic>.from(response);
      if (row['valid'] != true) {
        return PromotionValidationResult.invalid(
          row['error']?.toString() ?? 'This promotion code is invalid.',
        );
      }
      final eligible =
          (row['eligible_amount_before_discount'] as num?)?.toDouble() ?? 0;
      final discount = (row['discount_amount'] as num?)?.toDouble() ?? 0;
      return PromotionValidationResult(
        isApplicable: true,
        promotionId: row['promotion_id']?.toString(),
        influencerId: row['influencer_id']?.toString(),
        eligibleAmountBeforeDiscount: eligible,
        discountAmount: discount,
        customerPayableTotal:
            (row['customer_payable_total'] as num?)?.toDouble() ??
                eligible - discount,
        customerDiscountPercent: eligible > 0 ? discount / eligible * 100 : 0,
      );
    } on PostgrestException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('does not exist')) {
        return PromotionValidationResult.invalid(
          'Promotion validation is not available yet. Please try again later.',
        );
      }
      return PromotionValidationResult.invalid(
          'Promotion validation failed. Please try again.');
    } catch (_) {
      return PromotionValidationResult.invalid(
          'Promotion validation failed. Please try again.');
    }
  }
}
