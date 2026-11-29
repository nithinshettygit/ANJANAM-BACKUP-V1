import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/invoice/invoice_preview.dart';
import '../offline_sales/offline_invoice_pdf.dart';
import '../offline_sales/offline_sale_calculator.dart';
import '../offline_sales/offline_sales_service.dart';

enum _OfflineBillingSubsection { invoices, returns, gst }

class OfflineBillingPage extends StatefulWidget {
  const OfflineBillingPage({super.key});

  @override
  State<OfflineBillingPage> createState() => _OfflineBillingPageState();
}

class _OfflineBillingPageState extends State<OfflineBillingPage> {
  late final OfflineSalesService _service;
  final Map<String, int> _cart = {};
  final _name = TextEditingController();
  final _invoiceName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _gstin = TextEditingController();
  final _addressOriginal = TextEditingController();
  final _addressInvoice = TextEditingController();
  final _stateName = TextEditingController();
  final _stateCode = TextEditingController();
  final _amountPaid = TextEditingController();
  List<OfflineProduct> _products = [];
  List<Map<String, dynamic>> _invoices = [];
  List<Map<String, dynamic>> _returns = [];
  List<Map<String, dynamic>> _gstReconciliation = [];
  Map<String, dynamic> _settings = {};
  String? _selectedProductId;
  String? _newInvoiceId;
  bool _pendingInvoicePreviewOpened = false;
  _OfflineBillingSubsection? _activeSubsection;
  String _paymentMethod = 'cash';
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _service = OfflineSalesService(Supabase.instance.client);
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _invoiceName.dispose();
    _phone.dispose();
    _email.dispose();
    _gstin.dispose();
    _addressOriginal.dispose();
    _addressInvoice.dispose();
    _stateName.dispose();
    _stateCode.dispose();
    _amountPaid.dispose();
    super.dispose();
  }

  Future<void> _load({bool showLoading = true}) async {
    setState(() {
      _loading = showLoading;
      _loadError = null;
    });
    try {
      final values = await Future.wait<Object>([
        _service.fetchProducts(includeArchived: false),
        _service.fetchInvoices(),
        _service.fetchReturns(),
        _service.fetchSettings(),
        _service.fetchGstReconciliation(),
      ]);
      if (!mounted) return;
      setState(() {
        _products = values[0] as List<OfflineProduct>;
        if (_selectedProductId != null &&
            !_products.any(
              (product) =>
                  product.id == _selectedProductId &&
                  !product.isArchived &&
                  product.stockQuantity > 0,
            )) {
          _selectedProductId = null;
        }
        _invoices = values[1] as List<Map<String, dynamic>>;
        _returns = values[2] as List<Map<String, dynamic>>;
        _settings = values[3] as Map<String, dynamic>;
        _gstReconciliation = values[4] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '$error';
      });
    }
  }

  OfflineProduct? _productById(String id) {
    for (final product in _products) {
      if (product.id == id) return product;
    }
    return null;
  }

  Map<String, dynamic>? _invoiceById(String? id) {
    if (id == null) return null;
    for (final invoice in _invoices) {
      if ('${invoice['id']}' == id) return invoice;
    }
    return null;
  }

  double _lineTotal(OfflineProduct product, int quantity) {
    return _lineCalculation(product, quantity).grandTotal;
  }

  OfflineLineCalculation _lineCalculation(
      OfflineProduct product, int quantity) {
    return OfflineLineCalculation.calculate(
      quantity: quantity,
      unitPrice: product.offlineSellingPrice,
      discountPercent: product.discountPercent,
      gstRate: product.gstRate,
      priceIncludesGst: product.priceIncludesGst,
      gstRegistered: _settings['gst_registered'] == true,
      taxable: product.taxStatus == 'taxable',
      intraState: _isIntraState,
    );
  }

  OfflineLineCalculation _cartTotals() {
    var subtotal = 0.0;
    var discount = 0.0;
    var taxable = 0.0;
    var cgst = 0.0;
    var sgst = 0.0;
    var igst = 0.0;
    var total = 0.0;
    for (final entry in _cart.entries) {
      final product = _productById(entry.key);
      if (product == null) continue;
      final line = _lineCalculation(product, entry.value);
      subtotal += line.subtotal;
      discount += line.discount;
      taxable += line.taxableValue;
      cgst += line.cgst;
      sgst += line.sgst;
      igst += line.igst;
      total += line.grandTotal;
    }
    return OfflineLineCalculation(
      subtotal: subtotal,
      discount: discount,
      taxableValue: taxable,
      cgst: cgst,
      sgst: sgst,
      igst: igst,
      grandTotal: total,
    );
  }

  double get _total => _cartTotals().grandTotal;

  bool get _hasValidCustomerStateCode =>
      RegExp(r'^\d{2}$').hasMatch(_stateCode.text.trim());

  bool get _isIntraState =>
      _hasValidCustomerStateCode &&
      '${_settings['seller_state_code']}' == _stateCode.text.trim();

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _selectProduct(List<OfflineProduct> products) async {
    final selectedId = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var query = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final normalizedQuery = query.trim().toLowerCase();
            final filteredProducts = products.where((product) {
              return normalizedQuery.isEmpty ||
                  product.name.toLowerCase().contains(normalizedQuery) ||
                  product.sku.toLowerCase().contains(normalizedQuery) ||
                  (product.barcode ?? '')
                      .toLowerCase()
                      .contains(normalizedQuery);
            }).toList();
            return AlertDialog(
              title: const Text('Select offline product'),
              content: SizedBox(
                width: 520,
                height: (MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom -
                        210)
                    .clamp(140.0, 420.0)
                    .toDouble(),
                child: Column(
                  children: [
                    TextField(
                      onChanged: (value) => setDialogState(() => query = value),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Search name, SKU or barcode',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filteredProducts.isEmpty
                          ? Center(
                              child: Text(
                                normalizedQuery.isEmpty
                                    ? 'No products are available.'
                                    : 'No products match "$query".',
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView.separated(
                              itemCount: filteredProducts.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final product = filteredProducts[index];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    product.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    'SKU ${product.sku} · '
                                    '${product.stockQuantity} available · '
                                    '₹${product.offlineSellingPrice.toStringAsFixed(2)}',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () =>
                                      Navigator.pop(dialogContext, product.id),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
    if (selectedId != null && mounted) {
      setState(() => _selectedProductId = selectedId);
    }
  }

  void _addSelectedProduct() {
    final productId = _selectedProductId;
    if (productId == null) {
      _message('Select a product from offline inventory first.');
      return;
    }
    final product = _productById(productId);
    if (product == null || product.isArchived) {
      _message('This product is no longer available. Refresh the inventory.');
      return;
    }
    final next = (_cart[productId] ?? 0) + 1;
    if (next > product.stockQuantity) {
      _message('Only ${product.stockQuantity} units are available offline.');
      return;
    }
    setState(() => _cart[productId] = next);
    _message('${product.name} added to the bill.');
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty) {
      _message('Add at least one offline product.');
      return;
    }
    if (_stateName.text.trim().isEmpty ||
        !RegExp(r'^\d{2}$').hasMatch(_stateCode.text.trim())) {
      _message('Enter the customer state and its 2-digit GST state code.');
      return;
    }
    final paid = double.tryParse(_amountPaid.text.trim()) ?? _total;
    if (paid < 0 || paid > _total) {
      _message('Amount paid must be between ₹0 and the bill total.');
      return;
    }
    setState(() => _saving = true);
    try {
      final invoiceId = await _service.completeSale(
        items: _cart.entries
            .map((entry) => {
                  'product_id': entry.key,
                  'quantity': entry.value,
                })
            .toList(),
        paymentMethod: _paymentMethod,
        amountPaid: paid,
        customer: {
          'name_original': _name.text,
          'name_invoice':
              _invoiceName.text.trim().isEmpty ? _name.text : _invoiceName.text,
          'phone': _phone.text,
          'email': _email.text,
          'gstin': _gstin.text,
          'address_original': _addressOriginal.text,
          'address_invoice': _addressInvoice.text.isEmpty
              ? _addressOriginal.text
              : _addressInvoice.text,
          'state_name': _stateName.text,
          'state_code': _stateCode.text,
        },
      );
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _amountPaid.clear();
        _newInvoiceId = invoiceId;
        _pendingInvoicePreviewOpened = false;
      });
      _message('Offline sale completed. Invoice ID: $invoiceId');
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) _message('Sale was not completed: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editSettings() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OfflineSalesSettingsDialog(
        service: _service,
        settings: _settings,
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _createReturn(Map<String, dynamic> invoice) async {
    final items = (invoice['offline_invoice_items'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final result = await showDialog<(List<Map<String, dynamic>>, String)?>(
      context: context,
      builder: (_) => _OfflineReturnRequestDialog(items: items),
    );
    if (result == null) return;
    try {
      await _service.requestReturn(
        invoiceId: '${invoice['id']}',
        items: result.$1,
        reason: result.$2,
      );
      await _load();
      if (mounted) _message('Return request recorded for assessment.');
    } catch (error) {
      if (mounted) _message('Could not request return: $error');
    }
  }

  Future<void> _assessReturn(Map<String, dynamic> request) async {
    final result = await showDialog<(bool, bool, String)?>(
      context: context,
      builder: (_) => const _OfflineReturnAssessmentDialog(),
    );
    if (result == null) return;
    try {
      final creditNumber = await _service.assessReturn(
        returnId: '${request['id']}',
        accept: result.$1,
        restocked: result.$2,
        note: result.$3,
      );
      await _load();
      if (mounted) {
        _message(result.$1
            ? 'Return accepted. Credit note $creditNumber issued.'
            : 'Return rejected and recorded.');
      }
    } catch (error) {
      if (mounted) _message('Could not assess return: $error');
    }
  }

  Future<void> _recordPayment(Map<String, dynamic> invoice) async {
    final amountDue = (invoice['amount_due'] as num?)?.toDouble() ?? 0;
    final payment = await showDialog<Map<String, String>?>(
      context: context,
      builder: (_) => _OfflinePaymentDialog(amountDue: amountDue),
    );
    if (payment == null) return;
    try {
      await _service.recordPayment(
        invoiceId: '${invoice['id']}',
        paymentMethod: payment['method'] ?? 'cash',
        amount: double.parse(payment['amount']!),
        reference: payment['reference'] ?? '',
      );
      await _load();
      if (mounted) _message('Offline payment recorded.');
    } catch (error) {
      if (mounted) _message('Could not record payment: $error');
    }
  }

  Future<void> _cancelSale(Map<String, dynamic> invoice) async {
    final reason = await _reasonDialog('Cancel ${invoice['invoice_number']}');
    if (reason == null) return;
    try {
      final creditNumber = await _service.cancelSale(
        invoiceId: '${invoice['id']}',
        reason: reason,
      );
      await _load();
      if (mounted) {
        _message('Sale cancelled. Credit note $creditNumber issued.');
      }
    } catch (error) {
      if (mounted) _message('Could not cancel sale: $error');
    }
  }

  Future<String?> _reasonDialog(String title) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Reason (required)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back')),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<bool> _openInvoice(Map<String, dynamic> invoice,
      {required bool download}) async {
    try {
      final bytes = await OfflineInvoicePdf.generate(invoice);
      final name = '${invoice['invoice_number']}';
      if (download) {
        await downloadInvoicePdf(bytes, name: name);
      } else {
        await previewInvoicePdf(bytes, name: name);
      }
      return true;
    } catch (error) {
      if (mounted) _message('Could not generate invoice PDF: $error');
      return false;
    }
  }

  Future<void> _printNewInvoice(Map<String, dynamic> invoice) async {
    final opened = await _openInvoice(invoice, download: false);
    if (!opened || !mounted) return;
    setState(() => _pendingInvoicePreviewOpened = true);
  }

  void _archiveNewInvoice() {
    setState(() {
      _newInvoiceId = null;
      _pendingInvoicePreviewOpened = false;
    });
    _message('Invoice moved to the Offline invoices section.');
  }

  Future<void> _openCreditNote(
    Map<String, dynamic> invoice,
    Map<String, dynamic> creditNote,
  ) async {
    try {
      final bytes =
          await OfflineInvoicePdf.generateCreditNote(invoice, creditNote);
      await previewInvoicePdf(
        bytes,
        name: '${creditNote['credit_note_number']}',
      );
    } catch (error) {
      if (mounted) _message('Could not generate credit note PDF: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load offline billing: $_loadError'),
            const SizedBox(height: 8),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final activeProducts = _products
        .where((product) => !product.isArchived && product.stockQuantity > 0)
        .toList();
    final selectedProduct =
        _selectedProductId == null ? null : _productById(_selectedProductId!);
    final selectedProductCanBeAdded = selectedProduct != null &&
        !selectedProduct.isArchived &&
        selectedProduct.stockQuantity > (_cart[selectedProduct.id] ?? 0);
    final newInvoice = _invoiceById(_newInvoiceId);
    final pendingReturns = _returns
        .where((request) => request['status'] == 'pending_assessment')
        .toList();
    return Column(
      children: [
        Expanded(
          child: _activeSubsection == null
              ? ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        Text('Offline Billing',
                            style: Theme.of(context).textTheme.headlineSmall),
                        Wrap(spacing: 8, children: [
                          OutlinedButton.icon(
                            onPressed: _editSettings,
                            icon: const Icon(Icons.settings_outlined),
                            label: const Text('Invoice / GST setup'),
                          ),
                          IconButton(
                            tooltip: 'Refresh',
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                          ),
                        ]),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('New offline sale',
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: activeProducts.isEmpty
                                      ? null
                                      : () => _selectProduct(activeProducts),
                                  icon: const Icon(Icons.search),
                                  label: Text(
                                    selectedProduct == null
                                        ? 'Select from offline inventory'
                                        : '${selectedProduct.name} · ${selectedProduct.stockQuantity} in stock',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                FilledButton.icon(
                                  onPressed: selectedProductCanBeAdded
                                      ? _addSelectedProduct
                                      : null,
                                  icon: const Icon(Icons.add_shopping_cart),
                                  label: const Text('Add to bill'),
                                ),
                                if (activeProducts.isEmpty)
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        Navigator.of(context).pushNamed(
                                      '/admin/offline-inventory',
                                    ),
                                    icon:
                                        const Icon(Icons.inventory_2_outlined),
                                    label: const Text('Manage stock'),
                                  ),
                              ],
                            ),
                            if (activeProducts.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  _products
                                          .any((product) => !product.isArchived)
                                      ? 'No active stock is available to bill. Add stock in Offline Inventory.'
                                      : 'No active products found. Create a product in Offline Inventory.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            if (_cart.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ..._cart.entries.map((entry) {
                                final product = _productById(entry.key);
                                if (product == null) {
                                  return const SizedBox.shrink();
                                }
                                final line = _lineCalculation(
                                  product,
                                  entry.value,
                                );
                                final taxLabel = product.taxStatus != 'taxable'
                                    ? product.taxStatus
                                    : _settings['gst_registered'] == true
                                        ? 'GST ${product.gstRate}%'
                                        : 'GST ${product.gstRate}% configured · not charged';
                                return Card(
                                  margin: const EdgeInsets.only(top: 6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    child: Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 12,
                                      runSpacing: 4,
                                      children: [
                                        SizedBox(
                                          width: 260,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                product.name,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              Text(
                                                'SKU ${product.sku} · '
                                                '₹${product.offlineSellingPrice.toStringAsFixed(2)} each'
                                                ' · Discount ${product.discountPercent}%'
                                                ' · Line ₹${_lineTotal(product, entry.value).toStringAsFixed(2)}',
                                              ),
                                              Text(
                                                'HSN ${product.hsnCode ?? '—'} · '
                                                '$taxLabel · '
                                                '${product.priceIncludesGst ? 'price includes GST' : 'GST added to price'}',
                                              ),
                                              Text(
                                                _hasValidCustomerStateCode
                                                    ? 'Taxable ₹${line.taxableValue.toStringAsFixed(2)} · '
                                                        '${_isIntraState ? 'CGST ₹${line.cgst.toStringAsFixed(2)} · SGST ₹${line.sgst.toStringAsFixed(2)}' : 'IGST ₹${line.igst.toStringAsFixed(2)}'}'
                                                    : 'Taxable ₹${line.taxableValue.toStringAsFixed(2)} · '
                                                        'GST ₹${line.totalTax.toStringAsFixed(2)} · '
                                                        'Enter customer state code to determine CGST/SGST or IGST',
                                              ),
                                            ],
                                          ),
                                        ),
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 2,
                                          children: [
                                            IconButton(
                                              tooltip: 'Decrease quantity',
                                              onPressed: () => setState(() {
                                                if (entry.value <= 1) {
                                                  _cart.remove(entry.key);
                                                } else {
                                                  _cart[entry.key] =
                                                      entry.value - 1;
                                                }
                                              }),
                                              icon: const Icon(
                                                  Icons.remove_circle_outline),
                                            ),
                                            Text('${entry.value}'),
                                            IconButton(
                                              tooltip: 'Increase quantity',
                                              onPressed: entry.value >=
                                                      product.stockQuantity
                                                  ? null
                                                  : () => setState(() {
                                                        _cart[entry.key] =
                                                            entry.value + 1;
                                                      }),
                                              icon: const Icon(
                                                  Icons.add_circle_outline),
                                            ),
                                            IconButton(
                                              tooltip: 'Remove item',
                                              onPressed: () => setState(() =>
                                                  _cart.remove(entry.key)),
                                              icon: const Icon(
                                                  Icons.delete_outline),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ],
                            const Divider(),
                            Builder(builder: (context) {
                              final totals = _cartTotals();
                              return Card(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          Text(
                                            'Subtotal ₹${totals.subtotal.toStringAsFixed(2)}',
                                          ),
                                          Text(
                                            'Discount ₹${totals.discount.toStringAsFixed(2)}',
                                          ),
                                          Text(
                                            'Taxable ₹${totals.taxableValue.toStringAsFixed(2)}',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _settings['gst_registered'] != true
                                            ? 'GST not charged: seller GST registration is disabled.'
                                            : !_hasValidCustomerStateCode
                                                ? 'Enter a valid customer state code to determine whether GST is CGST + SGST or IGST.'
                                                : _isIntraState
                                                    ? 'Intra-state tax · CGST ₹${totals.cgst.toStringAsFixed(2)} + SGST ₹${totals.sgst.toStringAsFixed(2)}'
                                                    : 'Inter-state tax · IGST ₹${totals.igst.toStringAsFixed(2)}',
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Total: ₹${totals.grandTotal.toStringAsFixed(2)}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                _input(_name, 'Customer name'),
                                _input(_invoiceName,
                                    'Invoice display name (optional)'),
                                _input(_phone, 'Phone'),
                                _input(_email, 'Email'),
                                _input(_gstin, 'Customer GSTIN'),
                                _input(_stateName, 'State name'),
                                _input(
                                  _stateCode,
                                  'State code (2 digits)',
                                  onChanged: (_) => setState(() {}),
                                ),
                                _input(_amountPaid, 'Amount received',
                                    numeric: true),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _input(
                                _addressOriginal, 'Customer address (original)',
                                wide: true),
                            const SizedBox(height: 8),
                            _input(
                              _addressInvoice,
                              'Invoice display address (optional; Latin-script display if provided)',
                              wide: true,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              children: [
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: _paymentMethod,
                                    decoration: const InputDecoration(
                                      labelText: 'Payment method',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 'cash', child: Text('Cash')),
                                      DropdownMenuItem(
                                          value: 'card', child: Text('Card')),
                                      DropdownMenuItem(
                                          value: 'upi', child: Text('UPI')),
                                      DropdownMenuItem(
                                          value: 'bank_transfer',
                                          child: Text('Bank transfer')),
                                      DropdownMenuItem(
                                          value: 'credit',
                                          child: Text('Credit')),
                                      DropdownMenuItem(
                                          value: 'other', child: Text('Other')),
                                    ],
                                    onChanged: (value) => setState(() {
                                      _paymentMethod = value ?? 'cash';
                                      if (_paymentMethod == 'credit') {
                                        _amountPaid.text = '0';
                                      } else if (_amountPaid.text.trim() ==
                                          '0') {
                                        _amountPaid.clear();
                                      }
                                    }),
                                  ),
                                ),
                                FilledButton.icon(
                                  onPressed: _saving ? null : _completeSale,
                                  icon: _saving
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : const Icon(Icons.receipt_long),
                                  label: Text(_saving
                                      ? 'Completing…'
                                      : 'Complete sale'),
                                ),
                              ],
                            ),
                            if (_settings['gst_registered'] != true)
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text(
                                  'GST collection is disabled until GST registration is configured. Update setup before issuing a GST tax invoice.',
                                  style: TextStyle(color: Colors.deepOrange),
                                ),
                              ),
                            if (_settings['gst_registered'] == true &&
                                (_settings['seller_gstin'] == null ||
                                    '${_settings['seller_gstin']}'.isEmpty))
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text(
                                    'Seller GSTIN is missing; configure GST setup before billing.',
                                    style: TextStyle(color: Colors.red)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (newInvoice != null) _newInvoiceCard(newInvoice),
                  ],
                )
              : _subsectionPage(context, pendingReturns.length),
        ),
        _subsectionButtons(context, pendingReturns.length),
      ],
    );
  }

  Widget _newInvoiceCard(Map<String, dynamic> invoice) {
    final customer =
        invoice['customer_name_invoice'] ?? invoice['customer_name_original'];
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sale completed · Print this invoice',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '${invoice['invoice_number']} · ₹${_money(invoice['grand_total'])}'
              '${customer == null || '$customer'.trim().isEmpty ? '' : ' · $customer'}',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _printNewInvoice(invoice),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Print invoice'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openInvoice(invoice, download: true),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download PDF'),
                ),
                if (_pendingInvoicePreviewOpened)
                  OutlinedButton.icon(
                    onPressed: _archiveNewInvoice,
                    icon: const Icon(Icons.done),
                    label: const Text('Printed · move to invoices'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _pendingInvoicePreviewOpened
                  ? 'After printing, confirm to move this invoice to the invoices section.'
                  : 'This sale stays here until you print the invoice.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _subsectionPage(
    BuildContext context,
    int pendingReturnsCount,
  ) {
    final subsection = _activeSubsection!;
    final title = switch (subsection) {
      _OfflineBillingSubsection.invoices => 'Offline invoices',
      _OfflineBillingSubsection.returns => 'Offline returns',
      _OfflineBillingSubsection.gst => 'Offline GST reconciliation',
    };
    final children = switch (subsection) {
      _OfflineBillingSubsection.invoices => _invoices.isEmpty
          ? <Widget>[
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No offline invoices yet.'),
                ),
              ),
            ]
          : _invoices.map(_invoiceCard).toList(),
      _OfflineBillingSubsection.returns => _returns.isEmpty
          ? <Widget>[
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No offline returns yet.'),
                ),
              ),
            ]
          : _returns.map(_returnCard).toList(),
      _OfflineBillingSubsection.gst => _gstReconciliation.isEmpty
          ? <Widget>[
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No offline tax documents yet.'),
                ),
              ),
            ]
          : _gstReconciliation
              .map(
                (row) => Card(
                  child: ListTile(
                    title: Text(
                      '${row['tax_period']} · ${row['document_number']} · '
                      'HSN ${row['hsn_code'] ?? '—'} · GST ${row['gst_rate']}%',
                    ),
                    subtitle: Text(
                      'Place ${row['place_of_supply_code']} · '
                      'CGST ₹${_money(row['net_cgst'])} · '
                      'SGST ₹${_money(row['net_sgst'])} · '
                      'IGST ₹${_money(row['net_igst'])}',
                    ),
                    isThreeLine: true,
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Taxable ₹${_money(row['net_taxable_value'])}'),
                        Text('Gross ₹${_money(row['net_gross_value'])}'),
                      ],
                    ),
                  ),
                ),
              )
              .toList(),
    };

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _activeSubsection = null),
              icon: const Icon(Icons.point_of_sale_outlined),
              label: const Text('New sale'),
            ),
          ],
        ),
        if (subsection == _OfflineBillingSubsection.invoices)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${_invoices.length} invoices'),
          ),
        if (subsection == _OfflineBillingSubsection.returns)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('$pendingReturnsCount pending assessment'),
          ),
        if (subsection == _OfflineBillingSubsection.gst)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Offline invoices and credit notes grouped by period, HSN and place of supply.',
            ),
          ),
        ...children,
      ],
    );
  }

  Widget _subsectionButtons(
    BuildContext context,
    int pendingReturnsCount,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _subsectionButton(
                  compact: compact,
                  subsection: _OfflineBillingSubsection.invoices,
                  icon: Icons.receipt_long_outlined,
                  label: 'Invoices',
                  count: _invoices.length,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _subsectionButton(
                  compact: compact,
                  subsection: _OfflineBillingSubsection.returns,
                  icon: Icons.assignment_return_outlined,
                  label: 'Returns',
                  count: pendingReturnsCount,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _subsectionButton(
                  compact: compact,
                  subsection: _OfflineBillingSubsection.gst,
                  icon: Icons.account_balance_outlined,
                  label: 'GST',
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _subsectionButton({
    required bool compact,
    required _OfflineBillingSubsection subsection,
    required IconData icon,
    required String label,
    int? count,
  }) {
    final selected = _activeSubsection == subsection;
    final displayLabel = compact && count != null ? '$label ($count)' : label;
    void onPressed() {
      setState(() => _activeSubsection = selected ? null : subsection);
    }

    final content = compact
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20),
              const SizedBox(height: 3),
              Text(
                displayLabel,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  count == null ? label : '$label ($count)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
    final style = OutlinedButton.styleFrom(
      minimumSize: Size(0, compact ? 58 : 44),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 2 : 12,
        vertical: compact ? 5 : 8,
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
    );
    return selected
        ? FilledButton.tonal(
            onPressed: onPressed,
            style: style,
            child: content,
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: style,
            child: content,
          );
  }

  Widget _invoiceCard(Map<String, dynamic> invoice) {
    final isCompleted = invoice['invoice_status'] == 'completed';
    final creditNotes = (invoice['offline_credit_notes'] as List? ?? const [])
        .map((note) => Map<String, dynamic>.from(note as Map))
        .toList();
    final customer =
        invoice['customer_name_invoice'] ?? invoice['customer_name_original'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${invoice['invoice_number']} · ₹${_money(invoice['grand_total'])}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '${invoice['payment_status']} · ${invoice['payment_method']} · ${invoice['invoice_status']}'
              '${customer == null || '$customer'.trim().isEmpty ? '' : ' · $customer'}',
            ),
            Text('${invoice['invoice_date']}'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                IconButton(
                  tooltip: 'Print / preview',
                  onPressed: () => _openInvoice(invoice, download: false),
                  icon: const Icon(Icons.print_outlined),
                ),
                IconButton(
                  tooltip: 'Download invoice PDF',
                  onPressed: () => _openInvoice(invoice, download: true),
                  icon: const Icon(Icons.download_outlined),
                ),
                if (isCompleted && (invoice['amount_due'] as num? ?? 0) > 0)
                  IconButton(
                    tooltip: 'Record payment',
                    onPressed: () => _recordPayment(invoice),
                    icon: const Icon(Icons.payments_outlined),
                  ),
                if (creditNotes.isNotEmpty)
                  PopupMenuButton<String>(
                    tooltip: 'Credit notes',
                    onSelected: (id) {
                      final note =
                          creditNotes.firstWhere((note) => note['id'] == id);
                      _openCreditNote(invoice, note);
                    },
                    itemBuilder: (_) => creditNotes
                        .map((note) => PopupMenuItem<String>(
                              value: '${note['id']}',
                              child: Text(
                                  'Credit note ${note['credit_note_number']}'),
                            ))
                        .toList(),
                    icon: const Icon(Icons.request_quote_outlined),
                  ),
                if (isCompleted)
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'return') _createReturn(invoice);
                      if (value == 'cancel') _cancelSale(invoice);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'return', child: Text('Request return')),
                      PopupMenuItem(
                          value: 'cancel', child: Text('Cancel sale')),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _returnCard(Map<String, dynamic> request) {
    final invoice = request['offline_invoices'] as Map?;
    final pending = request['status'] == 'pending_assessment';
    return Card(
      child: ListTile(
        title: Text(
            'Return · ${invoice?['invoice_number'] ?? ''} · ${request['status']}'),
        subtitle: Text('${request['reason']}\n${request['created_at']}'),
        trailing: pending
            ? FilledButton(
                onPressed: () => _assessReturn(request),
                child: const Text('Assess'),
              )
            : Text(request['restock_approved'] == true
                ? 'Restocked'
                : 'Not restocked'),
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    bool wide = false,
    ValueChanged<String>? onChanged,
  }) =>
      SizedBox(
        width: wide ? double.infinity : 210,
        child: TextField(
          controller: controller,
          onChanged: onChanged,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : null,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );

  static String _money(dynamic value) {
    final amount =
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    return amount.toStringAsFixed(2);
  }
}

class _OfflineSalesSettingsDialog extends StatefulWidget {
  final OfflineSalesService service;
  final Map<String, dynamic> settings;

  const _OfflineSalesSettingsDialog(
      {required this.service, required this.settings});

  @override
  State<_OfflineSalesSettingsDialog> createState() =>
      _OfflineSalesSettingsDialogState();
}

class _OfflineSalesSettingsDialogState
    extends State<_OfflineSalesSettingsDialog> {
  late final TextEditingController _prefix;
  late final TextEditingController _stateCode;
  late final TextEditingController _stateName;
  late final TextEditingController _gstin;
  late bool _registered;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _prefix = TextEditingController(
        text: '${widget.settings['invoice_prefix'] ?? 'OFF'}');
    _stateCode = TextEditingController(
        text: '${widget.settings['seller_state_code'] ?? '32'}');
    _stateName = TextEditingController(
        text: '${widget.settings['seller_state_name'] ?? 'Kerala'}');
    _gstin =
        TextEditingController(text: '${widget.settings['seller_gstin'] ?? ''}');
    _registered = widget.settings['gst_registered'] == true;
  }

  @override
  void dispose() {
    _prefix.dispose();
    _stateCode.dispose();
    _stateName.dispose();
    _gstin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_prefix.text.trim().isEmpty ||
        _stateCode.text.trim().length != 2 ||
        _stateName.text.trim().isEmpty ||
        (_registered && _gstin.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('Enter invoice prefix, state and required GST details.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.saveSettings(
        invoicePrefix: _prefix.text,
        sellerStateCode: _stateCode.text,
        sellerStateName: _stateName.text,
        sellerGstin: _gstin.text,
        gstRegistered: _registered,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save billing setup: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Offline invoice and GST setup'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Seller legal name, address, phone and email are read from the separate Invoice & Label Settings. '
                  'Confirm these values and the GST treatment with your tax adviser before issuing invoices.',
                ),
                TextField(
                    controller: _prefix,
                    decoration:
                        const InputDecoration(labelText: 'Invoice prefix')),
                TextField(
                    controller: _stateName,
                    decoration:
                        const InputDecoration(labelText: 'Seller state')),
                TextField(
                  controller: _stateCode,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Seller GST state code (2 digits)'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Registered to collect GST'),
                  value: _registered,
                  onChanged: (value) => setState(() => _registered = value),
                ),
                if (_registered)
                  TextField(
                    controller: _gstin,
                    textCapitalization: TextCapitalization.characters,
                    decoration:
                        const InputDecoration(labelText: 'Seller GSTIN'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save setup')),
        ],
      );
}

class _OfflineReturnRequestDialog extends StatefulWidget {
  final List<Map<String, dynamic>> items;

  const _OfflineReturnRequestDialog({required this.items});

  @override
  State<_OfflineReturnRequestDialog> createState() =>
      _OfflineReturnRequestDialogState();
}

class _OfflineReturnRequestDialogState
    extends State<_OfflineReturnRequestDialog> {
  late final List<TextEditingController> _quantities;
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _quantities =
        widget.items.map((_) => TextEditingController(text: '0')).toList();
  }

  @override
  void dispose() {
    for (final controller in _quantities) {
      controller.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Request return'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...List.generate(widget.items.length, (index) {
                  final item = widget.items[index];
                  return Row(
                    children: [
                      Expanded(
                          child: Text(
                              '${item['product_name']} · sold ${item['quantity']}')),
                      SizedBox(
                        width: 90,
                        child: TextField(
                          controller: _quantities[index],
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Return qty'),
                        ),
                      ),
                    ],
                  );
                }),
                TextField(
                    controller: _reason,
                    decoration: const InputDecoration(labelText: 'Reason')),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                      'No stock is restored until an admin assesses and accepts the returned goods.'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final items = <Map<String, dynamic>>[];
              for (var index = 0; index < widget.items.length; index++) {
                final quantity =
                    int.tryParse(_quantities[index].text.trim()) ?? 0;
                if (quantity > 0) {
                  items.add({
                    'invoice_item_id': widget.items[index]['id'],
                    'quantity': quantity,
                  });
                }
              }
              if (items.isEmpty || _reason.text.trim().isEmpty) return;
              Navigator.pop(context, (items, _reason.text.trim()));
            },
            child: const Text('Submit return'),
          ),
        ],
      );
}

class _OfflineReturnAssessmentDialog extends StatefulWidget {
  const _OfflineReturnAssessmentDialog();

  @override
  State<_OfflineReturnAssessmentDialog> createState() =>
      _OfflineReturnAssessmentDialogState();
}

class _OfflineReturnAssessmentDialogState
    extends State<_OfflineReturnAssessmentDialog> {
  final _note = TextEditingController();
  bool _accept = true;
  bool _restock = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Assess returned goods'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Accept return'),
              value: _accept,
              onChanged: (value) => setState(() {
                _accept = value;
                if (!value) _restock = false;
              }),
            ),
            if (_accept)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Goods assessed as sellable; restore offline stock'),
                value: _restock,
                onChanged: (value) => setState(() => _restock = value ?? false),
              ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Assessment note (required)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back')),
          FilledButton(
            onPressed: () {
              if (_note.text.trim().isNotEmpty) {
                Navigator.pop(context, (_accept, _restock, _note.text.trim()));
              }
            },
            child: const Text('Record assessment'),
          ),
        ],
      );
}

class _OfflinePaymentDialog extends StatefulWidget {
  final double amountDue;

  const _OfflinePaymentDialog({required this.amountDue});

  @override
  State<_OfflinePaymentDialog> createState() => _OfflinePaymentDialogState();
}

class _OfflinePaymentDialogState extends State<_OfflinePaymentDialog> {
  late final TextEditingController _amount;
  final _reference = TextEditingController();
  String _method = 'cash';

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: widget.amountDue.toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
            'Record payment · due ₹${widget.amountDue.toStringAsFixed(2)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount received'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: const InputDecoration(labelText: 'Payment method'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
                DropdownMenuItem(
                    value: 'bank_transfer', child: Text('Bank transfer')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (value) => setState(() => _method = value ?? 'cash'),
            ),
            TextField(
              controller: _reference,
              decoration:
                  const InputDecoration(labelText: 'Reference (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final amount = double.tryParse(_amount.text.trim());
              if (amount == null || amount <= 0 || amount > widget.amountDue) {
                return;
              }
              Navigator.pop(context, {
                'amount': amount.toString(),
                'method': _method,
                'reference': _reference.text.trim(),
              });
            },
            child: const Text('Record'),
          ),
        ],
      );
}
