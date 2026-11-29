import 'package:supabase_flutter/supabase_flutter.dart';

class OfflineProduct {
  final String id;
  final String name;
  final String sku;
  final String? barcode;
  final String description;
  final double costPrice;
  final double mrp;
  final double offlineSellingPrice;
  final double discountPercent;
  final String? hsnCode;
  final double gstRate;
  final String taxStatus;
  final bool priceIncludesGst;
  final int stockQuantity;
  final bool isArchived;

  const OfflineProduct({
    required this.id,
    required this.name,
    required this.sku,
    required this.barcode,
    required this.description,
    required this.costPrice,
    required this.mrp,
    required this.offlineSellingPrice,
    required this.discountPercent,
    required this.hsnCode,
    required this.gstRate,
    required this.taxStatus,
    required this.priceIncludesGst,
    required this.stockQuantity,
    required this.isArchived,
  });

  factory OfflineProduct.fromJson(Map<String, dynamic> json) {
    double decimal(dynamic value) =>
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    return OfflineProduct(
      id: '${json['id']}',
      name: '${json['name'] ?? ''}',
      sku: '${json['sku'] ?? ''}',
      barcode: _optionalText(json['barcode']),
      description: '${json['description'] ?? ''}',
      costPrice: decimal(json['cost_price']),
      mrp: decimal(json['mrp']),
      offlineSellingPrice: decimal(json['offline_selling_price']),
      discountPercent: decimal(json['discount_percent']),
      hsnCode: _optionalText(json['hsn_code']),
      gstRate: decimal(json['gst_rate']),
      taxStatus: '${json['tax_status'] ?? 'taxable'}',
      priceIncludesGst: json['price_includes_gst'] != false,
      stockQuantity: (json['stock_quantity'] as num?)?.toInt() ?? 0,
      isArchived: json['is_archived'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        'sku': sku.trim(),
        'barcode': barcode?.trim().isEmpty == true ? null : barcode?.trim(),
        'description': description.trim(),
        'cost_price': costPrice,
        'mrp': mrp,
        'offline_selling_price': offlineSellingPrice,
        'discount_percent': discountPercent,
        'hsn_code': hsnCode?.trim().isEmpty == true ? null : hsnCode?.trim(),
        'gst_rate': gstRate,
        'tax_status': taxStatus,
        'price_includes_gst': priceIncludesGst,
        'is_archived': isArchived,
      };

  static String? _optionalText(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }
}

class OfflineSalesService {
  final SupabaseClient client;

  const OfflineSalesService(this.client);

  Future<List<OfflineProduct>> fetchProducts(
      {bool includeArchived = true}) async {
    final products = <OfflineProduct>[];
    var offset = 0;
    while (true) {
      var query = client.from('offline_products').select();
      if (!includeArchived) query = query.eq('is_archived', false);
      final rows = await query.order('name').range(offset, offset + 999);
      products.addAll(rows.map(
          (row) => OfflineProduct.fromJson(Map<String, dynamic>.from(row))));
      if (rows.length < 1000) return products;
      offset += 1000;
    }
  }

  Future<List<Map<String, dynamic>>> fetchStockMovements(
      String productId) async {
    final movements = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await client
          .from('offline_stock_movements')
          .select()
          .eq('product_id', productId)
          .order('created_at', ascending: false)
          .range(offset, offset + 999);
      movements.addAll(rows.map((row) => Map<String, dynamic>.from(row)));
      if (rows.length < 1000) return movements;
      offset += 1000;
    }
  }

  Future<void> saveProduct({
    String? productId,
    required OfflineProduct product,
    int openingStock = 0,
  }) async {
    await client.rpc('save_offline_product', params: {
      'p_product_id': productId,
      'p_data': product.toJson(),
      'p_opening_stock': openingStock,
    });
  }

  Future<void> adjustStock({
    required String productId,
    required int quantityChange,
    required String reason,
  }) async {
    await client.rpc('adjust_offline_stock', params: {
      'p_product_id': productId,
      'p_quantity_change': quantityChange,
      'p_reason': reason,
      'p_movement_type': quantityChange > 0 ? 'addition' : 'adjustment',
    });
  }

  Future<Map<String, dynamic>> fetchSettings() async {
    final row = await client
        .from('offline_sales_settings')
        .select()
        .eq('id', 1)
        .single();
    return Map<String, dynamic>.from(row);
  }

  Future<void> saveSettings({
    required String invoicePrefix,
    required String sellerStateCode,
    required String sellerStateName,
    required String sellerGstin,
    required bool gstRegistered,
  }) async {
    await client.rpc('update_offline_sales_settings', params: {
      'p_invoice_prefix': invoicePrefix,
      'p_seller_state_code': sellerStateCode,
      'p_seller_state_name': sellerStateName,
      'p_seller_gstin': sellerGstin,
      'p_gst_registered': gstRegistered,
    });
  }

  Future<List<Map<String, dynamic>>> fetchInvoices() async {
    final invoices = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await client
          .from('offline_invoices')
          .select(
            '*, offline_invoice_items(*), '
            'offline_invoice_payments(*), '
            'offline_credit_notes(*, offline_credit_note_items(*, '
            'offline_invoice_items(product_name, hsn_code, gst_rate)))',
          )
          .order('invoice_date', ascending: false)
          .range(offset, offset + 999);
      invoices.addAll(rows.map((row) => Map<String, dynamic>.from(row)));
      if (rows.length < 1000) return invoices;
      offset += 1000;
    }
  }

  Future<List<Map<String, dynamic>>> fetchReturns() async {
    final returns = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await client
          .from('offline_returns')
          .select(
              '*, offline_invoices(invoice_number), offline_return_items(*)')
          .order('created_at', ascending: false)
          .range(offset, offset + 999);
      returns.addAll(rows.map((row) => Map<String, dynamic>.from(row)));
      if (rows.length < 1000) return returns;
      offset += 1000;
    }
  }

  Future<List<Map<String, dynamic>>> fetchGstReconciliation() async {
    final records = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await client
          .from('offline_gst_reconciliation')
          .select()
          .order('tax_period', ascending: false)
          .range(offset, offset + 999);
      records.addAll(rows.map((row) => Map<String, dynamic>.from(row)));
      if (rows.length < 1000) return records;
      offset += 1000;
    }
  }

  Future<String> completeSale({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
    required double amountPaid,
    required Map<String, String> customer,
  }) async {
    final result = await client.rpc('complete_offline_sale', params: {
      'p_items': items,
      'p_payment_method': paymentMethod,
      'p_amount_paid': amountPaid,
      'p_customer_name': _nullIfBlank(customer['name_original']),
      'p_customer_invoice_name': _nullIfBlank(customer['name_invoice']),
      'p_customer_phone': _nullIfBlank(customer['phone']),
      'p_customer_email': _nullIfBlank(customer['email']),
      'p_customer_gstin': _nullIfBlank(customer['gstin']),
      'p_customer_address_original': _nullIfBlank(customer['address_original']),
      'p_customer_address_invoice': _nullIfBlank(customer['address_invoice']),
      'p_customer_state_name': customer['state_name'] ?? '',
      'p_customer_state_code': customer['state_code'] ?? '',
    });
    return result.toString();
  }

  Future<String> requestReturn({
    required String invoiceId,
    required List<Map<String, dynamic>> items,
    required String reason,
  }) async {
    final result = await client.rpc('request_offline_return', params: {
      'p_invoice_id': invoiceId,
      'p_items': items,
      'p_reason': reason,
    });
    return result.toString();
  }

  Future<void> recordPayment({
    required String invoiceId,
    required String paymentMethod,
    required double amount,
    required String reference,
  }) async {
    await client.rpc('record_offline_payment', params: {
      'p_invoice_id': invoiceId,
      'p_payment_method': paymentMethod,
      'p_amount': amount,
      'p_reference': reference.trim().isEmpty ? null : reference.trim(),
    });
  }

  Future<String> assessReturn({
    required String returnId,
    required bool accept,
    required bool restocked,
    required String note,
  }) async {
    final result = await client.rpc('assess_offline_return', params: {
      'p_return_id': returnId,
      'p_accept': accept,
      'p_restocked': restocked,
      'p_note': note,
    });
    return result.toString();
  }

  Future<String> cancelSale({
    required String invoiceId,
    required String reason,
  }) async {
    final result = await client.rpc('cancel_offline_sale', params: {
      'p_invoice_id': invoiceId,
      'p_reason': reason,
    });
    return result.toString();
  }

  static String? _nullIfBlank(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
