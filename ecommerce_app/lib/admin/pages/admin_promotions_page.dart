import 'package:ecommerce_app/core/supabase/supabase_client_provider.dart';
import 'package:ecommerce_app/core/formatting/inr_format.dart';
import 'package:ecommerce_app/features/influencers/data/services/influencer_service.dart';
import 'package:ecommerce_app/features/promotions/data/services/promotion_service.dart';
import 'package:ecommerce_app/features/promotions/domain/promotion_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'order_details_page.dart';

class AdminPromotionsPage extends ConsumerStatefulWidget {
  const AdminPromotionsPage({super.key});

  @override
  ConsumerState<AdminPromotionsPage> createState() =>
      _AdminPromotionsPageState();
}

class _AdminPromotionsPageState extends ConsumerState<AdminPromotionsPage> {
  late Future<List<Object>> _dataFuture;

  @override
  void initState() {
    super.initState();
    _dataFuture = _loadData();
  }

  Future<List<Object>> _loadData() {
    final client = ref.read(supabaseClientProvider);
    final service = PromotionService(client);
    final influencerService = InfluencerService(client);

    return Future.wait<Object>([
      service.fetchPromotions(),
      service.fetchPromotionUsageCounts(),
      influencerService.fetchInfluencers(),
    ]);
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _dataFuture = _loadData();
    });
  }

  Future<void> _showUsageDetails(
    BuildContext context,
    PromotionRule promotion,
  ) async {
    final usageFuture = PromotionService(ref.read(supabaseClientProvider))
        .fetchPromotionUsageDetails(promotion.id);
    final hasInfluencer = promotion.influencerId?.isNotEmpty == true;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${promotion.code} usage'),
        content: SizedBox(
          width: MediaQuery.of(dialogContext).size.width > 900
              ? 820
              : MediaQuery.of(dialogContext).size.width * 0.9,
          height: MediaQuery.of(dialogContext).size.height * 0.7,
          child: FutureBuilder<List<PromotionUsageRecord>>(
            future: usageFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    'Could not load promotion usage.\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                );
              }

              final records = snapshot.data ?? const <PromotionUsageRecord>[];
              final uniqueUsers =
                  records.map((record) => record.userId).toSet().length;
              final totalDiscount = records.fold<double>(
                0,
                (total, record) => total + record.discountAmount,
              );
              final totalCommission = records.fold<double>(
                0,
                (total, record) => total + record.commissionAmount,
              );
              final payableCommission =
                  records.where((record) => record.payoutEligible).fold<double>(
                        0,
                        (total, record) => total + record.commissionAmount,
                      );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _usageMetric('Orders', '${records.length}'),
                      _usageMetric('Users', '$uniqueUsers'),
                      _usageMetric(
                        'Discounts given',
                        formatInrCompact(totalDiscount),
                      ),
                      if (hasInfluencer) ...[
                        _usageMetric(
                          'Commission accrued',
                          formatInrCompact(totalCommission),
                        ),
                        _usageMetric(
                          'Payable (delivered)',
                          formatInrCompact(payableCommission),
                        ),
                      ],
                    ],
                  ),
                  if (hasInfluencer) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Payout is calculated from delivered, non-refunded orders. '
                      'This screen does not track payouts already made.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const Divider(height: 24),
                  Expanded(
                    child: records.isEmpty
                        ? const Center(
                            child: Text('No qualifying promotion usage yet.'),
                          )
                        : ListView.separated(
                            itemCount: records.length,
                            separatorBuilder: (context, index) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final record = records[index];
                              final customerName = record.customerName.isEmpty
                                  ? 'User'
                                  : record.customerName;
                              final shortOrderId = record.orderId.length > 8
                                  ? record.orderId.substring(0, 8)
                                  : record.orderId;
                              final orderStatus = record.orderStatus.isEmpty
                                  ? 'Unknown'
                                  : record.orderStatus;
                              final paymentLabel = [
                                if (record.paymentMethod.isNotEmpty)
                                  record.paymentMethod.toUpperCase(),
                                if (record.paymentStatus.isNotEmpty)
                                  record.paymentStatus,
                              ].join(' • ');

                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => AdminOrderDetailsPage(
                                        orderId: record.orderId,
                                      ),
                                    ),
                                  );
                                },
                                title: Text(
                                  '$customerName • Order #$shortOrderId',
                                ),
                                subtitle: Text(
                                  [
                                    if (record.customerEmail != null)
                                      record.customerEmail!,
                                    'Order date: ${_formatDate(record.orderCreatedAt.toLocal())}',
                                    'Status: $orderStatus${paymentLabel.isEmpty ? '' : ' • $paymentLabel'}',
                                    if (hasInfluencer)
                                      record.payoutEligible
                                          ? 'Commission: ${formatInrCompact(record.commissionAmount)} • Payable'
                                          : 'Commission: ${formatInrCompact(record.commissionAmount)} • Not payable yet',
                                  ].join('\n'),
                                ),
                                trailing: Text(
                                  'Discount\n${formatInrCompact(record.discountAmount)}',
                                  textAlign: TextAlign.end,
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _usageMetric(String label, String value) {
    return SizedBox(
      width: 150,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(
                value,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Object>>(
      future: _dataFuture,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <Object>[];
        final items = rows.isNotEmpty
            ? rows[0] as List<PromotionRule>
            : const <PromotionRule>[];
        final usageCounts = rows.length > 1
            ? rows[1] as Map<String, int>
            : const <String, int>{};
        final influencers = rows.length > 2
            ? rows[2] as List<InfluencerRecord>
            : const <InfluencerRecord>[];
        final influencerNames = {
          for (final influencer in influencers) influencer.id: influencer.name,
        };

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Promotions'),
            actions: [
              IconButton(
                tooltip: 'Add promotion',
                onPressed: () => _showCreateDialog(
                  context,
                  ref,
                  influencerOptions: influencers,
                ),
                icon: const Icon(Icons.add),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: snapshot.hasError
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, size: 40),
                        const SizedBox(height: 12),
                        const Text('Could not load promotions.'),
                        const SizedBox(height: 8),
                        Text(
                          snapshot.error.toString(),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                : items.isEmpty
                    ? const Center(
                        child: Text('No promotions configured yet.'),
                      )
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final p = items[index];
                          final uses = usageCounts[p.id] ?? 0;
                          final influencerLabel = (p.influencerId == null ||
                                  p.influencerId!.isEmpty)
                              ? 'General'
                              : influencerNames[p.influencerId] ??
                                  'Influencer ${p.influencerId}';
                          final maxDiscountLabel = p.maximumDiscount == null
                              ? 'No cap'
                              : p.discountType ==
                                      PromotionDiscountType.percentage
                                  ? 'INR ${p.maximumDiscount}'
                                  : 'INR ${p.maximumDiscount} (not used for fixed discounts)';
                          final validFromLabel = p.validFrom == null
                              ? 'No start date'
                              : _formatDate(p.validFrom!.toLocal());
                          final validUntilLabel = p.validUntil == null
                              ? 'No expiry'
                              : _formatDate(p.validUntil!.toLocal());
                          final productsLabel = p.applicableProductIds.isEmpty
                              ? 'All products'
                              : p.applicableProductIds.join(', ');

                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              title: Text(p.code),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Discount: ${p.discountType.name} ${p.discountValue}${p.discountType == PromotionDiscountType.percentage ? '%' : ' INR'} • Commission: ${p.commissionType.name} ${p.commissionValue}${p.commissionType == PromotionCommissionType.percentage ? '%' : ' INR'}',
                                  ),
                                  Text('Influencer: $influencerLabel'),
                                  Text(
                                    'Uses: $uses / ${p.usageLimit?.toString() ?? 'Unlimited'} • Per customer: ${p.perUserUsageLimit?.toString() ?? 'Unlimited'}',
                                  ),
                                  Text(
                                    'Minimum order: INR ${p.minimumOrderValue} • Maximum discount: $maxDiscountLabel',
                                  ),
                                  Text(
                                    'Valid: $validFromLabel – $validUntilLabel',
                                  ),
                                  Text('Products: $productsLabel'),
                                  TextButton.icon(
                                    onPressed: () =>
                                        _showUsageDetails(context, p),
                                    icon: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Usage details'),
                                  ),
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Chip(
                                    label: Text(
                                        p.isActive ? 'Active' : 'Inactive'),
                                    backgroundColor: p.isActive
                                        ? Colors.green.shade100
                                        : Colors.grey.shade200,
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Edit promotion',
                                    onPressed: () => _showCreateDialog(
                                      context,
                                      ref,
                                      existing: p,
                                      influencerOptions: influencers,
                                    ),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete promotion',
                                    onPressed: () => _confirmDeletePromotion(
                                      context,
                                      ref,
                                      p,
                                    ),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        );
      },
    );
  }

  String _formatDate(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  Future<void> _confirmDeletePromotion(
    BuildContext context,
    WidgetRef ref,
    PromotionRule promotion,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete promotion'),
        content: Text('Delete ${promotion.code}? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await PromotionService(ref.read(supabaseClientProvider))
          .deletePromotion(promotion.id);
      if (!context.mounted) return;
      _refresh();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    WidgetRef ref, {
    PromotionRule? existing,
    List<InfluencerRecord> influencerOptions = const <InfluencerRecord>[],
  }) async {
    if (!context.mounted) return;

    final service = PromotionService(ref.read(supabaseClientProvider));
    final formKey = GlobalKey<FormState>();
    final today = DateUtils.dateOnly(DateTime.now());
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final discountValueCtrl =
        TextEditingController(text: existing?.discountValue.toString() ?? '10');
    final commissionValueCtrl = TextEditingController(
        text: existing?.commissionValue.toString() ?? '5');
    final minimumOrderCtrl = TextEditingController(
        text: existing?.minimumOrderValue.toString() ?? '0');
    final maxDiscountCtrl = TextEditingController(
        text: existing?.maximumDiscount?.toString() ?? '');
    final usageLimitCtrl =
        TextEditingController(text: existing?.usageLimit?.toString() ?? '');
    final userLimitCtrl = TextEditingController(
        text: existing?.perUserUsageLimit?.toString() ?? '');
    final productIdsCtrl = TextEditingController(
      text: existing == null || existing.applicableProductIds.isEmpty
          ? ''
          : existing.applicableProductIds.join(', '),
    );
    final validFromNotifier = ValueNotifier<DateTime?>(
      existing == null ? today : existing.validFrom?.toLocal(),
    );
    final validUntilNotifier = ValueNotifier<DateTime?>(
      existing == null
          ? today.add(const Duration(days: 365))
          : existing.validUntil?.toLocal(),
    );
    final selectedInfluencerNotifier =
        ValueNotifier<String?>(existing?.influencerId);
    var discountType =
        existing?.discountType ?? PromotionDiscountType.percentage;
    var commissionType =
        existing?.commissionType ?? PromotionCommissionType.percentage;
    var isActive = existing?.isActive ?? true;

    String? validateDecimal(
      String? value, {
      required String label,
      bool required = false,
      bool percentage = false,
    }) {
      final text = (value ?? '').trim();
      if (text.isEmpty) {
        return required ? '$label is required' : null;
      }

      final parsed = double.tryParse(text);
      if (parsed == null || !parsed.isFinite) {
        return 'Enter a valid $label';
      }
      if (parsed < 0) {
        return '$label cannot be negative';
      }
      if (!RegExp(r'^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$').hasMatch(text)) {
        return '$label can have at most 2 decimal places';
      }
      if (parsed > 9999999999.99) {
        return '$label exceeds the maximum supported value';
      }
      if (percentage && parsed > 100) {
        return '$label cannot exceed 100%';
      }
      return null;
    }

    String? validateLimit(String? value, String label) {
      final text = (value ?? '').trim();
      if (text.isEmpty) return null;

      final parsed = int.tryParse(text);
      if (parsed == null || parsed <= 0 || parsed > 2147483647) {
        return '$label must be a supported positive whole number';
      }
      return null;
    }

    // ignore: use_build_context_synchronously
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(existing == null ? 'Add promotion' : 'Edit promotion'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(labelText: 'Code'),
                      validator: (value) =>
                          (value ?? '').trim().isEmpty ? 'Enter a code' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: selectedInfluencerNotifier.value,
                      decoration: const InputDecoration(
                          labelText: 'Influencer (optional)'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('General promotion'),
                        ),
                        ...influencerOptions.map(
                          (influencer) => DropdownMenuItem<String?>(
                            value: influencer.id,
                            child: Text(influencer.name),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          selectedInfluencerNotifier.value = value,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<PromotionDiscountType>(
                      initialValue: discountType,
                      decoration:
                          const InputDecoration(labelText: 'Discount type'),
                      items: PromotionDiscountType.values
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          discountType = value ?? discountType,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: discountValueCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'Discount value'),
                      validator: (value) => validateDecimal(
                        value,
                        label: 'Discount value',
                        required: true,
                        percentage:
                            discountType == PromotionDiscountType.percentage,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<PromotionCommissionType>(
                      initialValue: commissionType,
                      decoration:
                          const InputDecoration(labelText: 'Commission type'),
                      items: PromotionCommissionType.values
                          .map(
                            (type) => DropdownMenuItem(
                              value: type,
                              child: Text(type.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          commissionType = value ?? commissionType,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: commissionValueCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'Commission value'),
                      validator: (value) => validateDecimal(
                        value,
                        label: 'Commission value',
                        required: true,
                        percentage: commissionType ==
                            PromotionCommissionType.percentage,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: minimumOrderCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Minimum order value'),
                      validator: (value) =>
                          validateDecimal(value, label: 'Minimum order value'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: maxDiscountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText:
                              'Max discount (optional, percentage discount only)'),
                      validator: (value) =>
                          validateDecimal(value, label: 'Max discount'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: usageLimitCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Usage limit (optional)'),
                      validator: (value) => validateLimit(value, 'Usage limit'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: userLimitCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Per-user limit (optional)'),
                      validator: (value) =>
                          validateLimit(value, 'Per-user limit'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: productIdsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Applicable product IDs (optional)',
                        hintText: 'comma-separated product UUIDs',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ValueListenableBuilder<DateTime?>(
                      valueListenable: validFromNotifier,
                      builder: (context, validFrom, _) {
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Valid from'),
                          subtitle: Text(
                            validFrom == null
                                ? 'Not set'
                                : '${validFrom.toLocal().day}/${validFrom.toLocal().month}/${validFrom.toLocal().year}',
                          ),
                          trailing: const Icon(Icons.calendar_today_outlined),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: validFrom ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              validFromNotifier.value = picked;
                            }
                          },
                        );
                      },
                    ),
                    ValueListenableBuilder<DateTime?>(
                      valueListenable: validUntilNotifier,
                      builder: (context, validUntil, _) {
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Valid until'),
                          subtitle: Text(
                            validUntil == null
                                ? 'Not set'
                                : '${validUntil.toLocal().day}/${validUntil.toLocal().month}/${validUntil.toLocal().year}',
                          ),
                          trailing: const Icon(Icons.calendar_today_outlined),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: validUntil ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              validUntilNotifier.value = picked;
                            }
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      value: isActive,
                      onChanged: (value) => isActive = value,
                      title: const Text('Active'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final dateError = PromotionRule.validateDateRange(
                  validFromNotifier.value,
                  validUntilNotifier.value,
                );
                if (dateError != null) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text(dateError)),
                  );
                  return;
                }

                final productIds = productIdsCtrl.text
                    .split(',')
                    .map((id) => id.trim())
                    .where((id) => id.isNotEmpty)
                    .toList();
                final discountValue =
                    double.parse(discountValueCtrl.text.trim());
                final commissionValue =
                    double.parse(commissionValueCtrl.text.trim());
                final minimumOrderText = minimumOrderCtrl.text.trim();
                final minimumOrderValue = minimumOrderText.isEmpty
                    ? 0.0
                    : double.parse(minimumOrderText);
                final maximumDiscountText = maxDiscountCtrl.text.trim();
                final maximumDiscount = maximumDiscountText.isEmpty
                    ? null
                    : double.parse(maximumDiscountText);
                final usageLimitText = usageLimitCtrl.text.trim();
                final usageLimit =
                    usageLimitText.isEmpty ? null : int.parse(usageLimitText);
                final userLimitText = userLimitCtrl.text.trim();
                final perUserUsageLimit =
                    userLimitText.isEmpty ? null : int.parse(userLimitText);

                try {
                  if (existing != null) {
                    await service.updatePromotion(
                      id: existing.id,
                      code: codeCtrl.text,
                      influencerId: selectedInfluencerNotifier.value,
                      discountType: discountType,
                      discountValue: discountValue,
                      commissionType: commissionType,
                      commissionValue: commissionValue,
                      minimumOrderValue: minimumOrderValue,
                      maximumDiscount: maximumDiscount,
                      usageLimit: usageLimit,
                      perUserUsageLimit: perUserUsageLimit,
                      validFrom: validFromNotifier.value,
                      validUntil: validUntilNotifier.value,
                      applicableProductIds: productIds,
                      isActive: isActive,
                    );
                  } else {
                    await service.savePromotion(
                      code: codeCtrl.text,
                      influencerId: selectedInfluencerNotifier.value,
                      discountType: discountType,
                      discountValue: discountValue,
                      commissionType: commissionType,
                      commissionValue: commissionValue,
                      minimumOrderValue: minimumOrderValue,
                      maximumDiscount: maximumDiscount,
                      usageLimit: usageLimit,
                      perUserUsageLimit: perUserUsageLimit,
                      validFrom: validFromNotifier.value,
                      validUntil: validUntilNotifier.value,
                      applicableProductIds: productIds,
                      isActive: isActive,
                    );
                  }
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  _refresh();
                } catch (e) {
                  if (!dialogContext.mounted) return;
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }
}
