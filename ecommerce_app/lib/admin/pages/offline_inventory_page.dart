import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../offline_sales/offline_product_validation.dart';
import '../offline_sales/offline_sales_service.dart';

class OfflineInventoryPage extends StatefulWidget {
  const OfflineInventoryPage({super.key});

  @override
  State<OfflineInventoryPage> createState() => _OfflineInventoryPageState();
}

class _OfflineInventoryPageState extends State<OfflineInventoryPage> {
  late final OfflineSalesService _service;
  late Future<List<OfflineProduct>> _products;
  String _search = '';
  bool _includeArchived = false;

  @override
  void initState() {
    super.initState();
    _service = OfflineSalesService(Supabase.instance.client);
    _reload();
  }

  void _reload() {
    _products = _service.fetchProducts();
  }

  Future<void> _editProduct([OfflineProduct? product]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _OfflineProductDialog(service: _service, product: product),
    );
    if (saved == true && mounted) setState(_reload);
  }

  Future<void> _adjustStock(
    OfflineProduct product, {
    required bool addition,
  }) async {
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _StockAdjustmentDialog(
        availableStock: product.stockQuantity,
        initialAddition: addition,
      ),
    );
    if (result == null) return;
    try {
      await _service.adjustStock(
        productId: product.id,
        quantityChange: result.$1,
        reason: result.$2,
      );
      if (!mounted) return;
      setState(_reload);
      _message('Offline stock updated');
    } catch (error) {
      if (mounted) _message('Could not update stock: $error');
    }
  }

  Future<void> _showHistory(OfflineProduct product) async {
    try {
      final rows = await _service.fetchStockMovements(product.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Stock history · ${product.name}'),
          content: SizedBox(
            width: 520,
            child: rows.isEmpty
                ? const Text('No stock movements recorded.')
                : ListView(
                    shrinkWrap: true,
                    children: rows.map((row) {
                      final changed = (row['quantity_change'] as num).toInt();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            '${row['movement_type']} · ${changed > 0 ? '+' : ''}$changed'),
                        subtitle:
                            Text('${row['reason']}\n${row['created_at']}'),
                        trailing: Text('Balance ${row['quantity_after']}'),
                      );
                    }).toList(),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _message('Could not load stock history: $error');
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<OfflineProduct>>(
        future: _products,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Could not load offline inventory: ${snapshot.error}'),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => setState(_reload),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          final all = snapshot.data ?? const <OfflineProduct>[];
          final query = _search.trim().toLowerCase();
          final products = all.where((product) {
            if (!_includeArchived && product.isArchived) return false;
            return query.isEmpty ||
                product.name.toLowerCase().contains(query) ||
                product.sku.toLowerCase().contains(query) ||
                (product.barcode ?? '').toLowerCase().contains(query);
          }).toList();
          final activeProducts =
              all.where((product) => !product.isArchived).toList();
          final activeStock = activeProducts.fold<int>(
            0,
            (total, product) => total + product.stockQuantity,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text('Offline Inventory',
                      style: Theme.of(context).textTheme.headlineSmall),
                  Wrap(
                    spacing: 8,
                    children: [
                      IconButton(
                        tooltip: 'Refresh inventory',
                        onPressed: () => setState(_reload),
                        icon: const Icon(Icons.refresh),
                      ),
                      FilledButton.icon(
                        onPressed: () => _editProduct(),
                        icon: const Icon(Icons.add),
                        label: const Text('New offline product'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 340,
                    child: TextField(
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Search offline name, SKU or barcode',
                        border: OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: () => setState(() => _search = ''),
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                      onChanged: (value) => setState(() => _search = value),
                    ),
                  ),
                  FilterChip(
                    label: const Text('Include archived'),
                    selected: _includeArchived,
                    onSelected: (value) =>
                        setState(() => _includeArchived = value),
                  ),
                  Text(
                    '${products.length} shown · ${activeProducts.length} active · '
                    '$activeStock units in active stock',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: products.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              query.isEmpty
                                  ? Icons.inventory_2_outlined
                                  : Icons.search_off,
                              size: 40,
                              color: Theme.of(context).colorScheme.outline,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              query.isEmpty
                                  ? 'No offline products yet.'
                                  : 'No products match "$_search".',
                            ),
                            if (query.isEmpty) ...[
                              const SizedBox(height: 8),
                              FilledButton.icon(
                                onPressed: () => _editProduct(),
                                icon: const Icon(Icons.add),
                                label: const Text('Create offline product'),
                              ),
                            ],
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: products.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final product = products[index];
                          final netPrice = product.offlineSellingPrice *
                              (1 - product.discountPercent / 100);
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          product.name,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        tooltip: 'More product actions',
                                        onSelected: (action) {
                                          switch (action) {
                                            case 'edit':
                                              _editProduct(product);
                                              break;
                                            case 'history':
                                              _showHistory(product);
                                              break;
                                          }
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'edit',
                                            child: Text('Edit / archive'),
                                          ),
                                          PopupMenuItem(
                                            value: 'history',
                                            child: Text('Stock history'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      Chip(
                                        avatar: Icon(
                                          product.stockQuantity == 0
                                              ? Icons.remove_shopping_cart
                                              : Icons.inventory_2_outlined,
                                          size: 18,
                                        ),
                                        label: Text(
                                          product.stockQuantity == 0
                                              ? 'Out of stock'
                                              : '${product.stockQuantity} in stock',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      if (product.isArchived)
                                        const Chip(
                                          label: Text('Archived'),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                    ],
                                  ),
                                  Text(
                                    'SKU ${product.sku}'
                                    '${product.barcode == null ? '' : ' · Barcode ${product.barcode}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Offline price ₹${netPrice.toStringAsFixed(2)}'
                                    ' · MRP ₹${product.mrp.toStringAsFixed(2)}'
                                    ' · ${product.taxStatus == 'taxable' ? 'HSN ${product.hsnCode ?? '—'} · GST ${product.gstRate}%' : product.taxStatus}'
                                    ' · ${product.priceIncludesGst ? 'price includes GST' : 'GST added to price'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () => _adjustStock(
                                          product,
                                          addition: true,
                                        ),
                                        icon: const Icon(
                                            Icons.add_circle_outline),
                                        label: const Text('Add stock'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: product.stockQuantity == 0
                                            ? null
                                            : () => _adjustStock(
                                                  product,
                                                  addition: false,
                                                ),
                                        icon: const Icon(
                                            Icons.remove_circle_outline),
                                        label: const Text('Remove stock'),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => _showHistory(product),
                                        icon: const Icon(Icons.history),
                                        label: const Text('History'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      );
}

class _OfflineProductDialog extends StatefulWidget {
  final OfflineSalesService service;
  final OfflineProduct? product;

  const _OfflineProductDialog({required this.service, this.product});

  @override
  State<_OfflineProductDialog> createState() => _OfflineProductDialogState();
}

class _OfflineProductDialogState extends State<_OfflineProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _sku;
  late final TextEditingController _barcode;
  late final TextEditingController _description;
  late final TextEditingController _cost;
  late final TextEditingController _mrp;
  late final TextEditingController _price;
  late final TextEditingController _discount;
  late final TextEditingController _hsn;
  late final TextEditingController _gst;
  late final TextEditingController _openingStock;
  late bool _archived;
  late bool _priceIncludesGst;
  late String _taxStatus;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _name = TextEditingController(text: product?.name ?? '');
    _sku = TextEditingController(text: product?.sku ?? '');
    _barcode = TextEditingController(text: product?.barcode ?? '');
    _description = TextEditingController(text: product?.description ?? '');
    _cost = TextEditingController(text: product?.costPrice.toString() ?? '0');
    _mrp = TextEditingController(text: product?.mrp.toString() ?? '0');
    _price = TextEditingController(
        text: product?.offlineSellingPrice.toString() ?? '0');
    _discount =
        TextEditingController(text: product?.discountPercent.toString() ?? '0');
    _hsn = TextEditingController(text: product?.hsnCode ?? '');
    _gst = TextEditingController(text: product?.gstRate.toString() ?? '0');
    _openingStock = TextEditingController(text: '0');
    _archived = product?.isArchived ?? false;
    _priceIncludesGst = product?.priceIncludesGst ?? true;
    _taxStatus = product?.taxStatus ?? 'taxable';
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _sku,
      _barcode,
      _description,
      _cost,
      _mrp,
      _price,
      _discount,
      _hsn,
      _gst,
      _openingStock,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController controller) =>
      double.parse(controller.text.trim());

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final product = OfflineProduct(
        id: widget.product?.id ?? '',
        name: _name.text,
        sku: _sku.text,
        barcode: _barcode.text.trim().isEmpty ? null : _barcode.text,
        description: _description.text,
        costPrice: _number(_cost),
        mrp: _number(_mrp),
        offlineSellingPrice: _number(_price),
        discountPercent: _number(_discount),
        hsnCode: _hsn.text.trim().isEmpty ? null : _hsn.text,
        gstRate: _number(_gst),
        taxStatus: _taxStatus,
        priceIncludesGst: _priceIncludesGst,
        stockQuantity: widget.product?.stockQuantity ?? 0,
        isArchived: _archived,
      );
      await widget.service.saveProduct(
        productId: widget.product?.id,
        product: product,
        openingStock:
            widget.product == null ? int.parse(_openingStock.text.trim()) : 0,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save product: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.product == null
            ? 'New offline product'
            : 'Edit offline product'),
        content: SizedBox(
          width: 520,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _field(_name, 'Product name', validator: _required),
                  _field(_sku, 'SKU', validator: _required),
                  _field(_barcode, 'Barcode (optional)'),
                  _field(_description, 'Description', maxLines: 2),
                  Row(children: [
                    Expanded(
                        child: _field(_cost, 'Cost price',
                            validator: validateOfflineNumber)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _field(
                      _mrp,
                      'MRP',
                      validator: (value) => validateOfflineMrp(
                        value,
                        offlineSellingPrice: _price.text,
                      ),
                    )),
                  ]),
                  Row(children: [
                    Expanded(
                        child: _field(_price, 'Offline price before discount',
                            validator: validateOfflineNumber)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _field(_discount, 'Discount %',
                            validator: (value) => validateOfflineNumber(
                                  value,
                                  maximum: 100,
                                ))),
                  ]),
                  Row(children: [
                    Expanded(
                      child: _field(
                        _hsn,
                        'HSN',
                        validator: (value) => validateOfflineHsn(
                          value,
                          isRequired: _taxStatus == 'taxable',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _field(_gst, 'GST rate %',
                            validator: (value) => validateOfflineNumber(
                                  value,
                                  maximum: 100,
                                ))),
                  ]),
                  DropdownButtonFormField<String>(
                    initialValue: _taxStatus,
                    decoration:
                        const InputDecoration(labelText: 'Tax classification'),
                    items: const [
                      DropdownMenuItem(
                          value: 'taxable', child: Text('Taxable')),
                      DropdownMenuItem(value: 'exempt', child: Text('Exempt')),
                      DropdownMenuItem(
                          value: 'zero_rated', child: Text('Zero rated')),
                    ],
                    onChanged: (value) =>
                        setState(() => _taxStatus = value ?? 'taxable'),
                  ),
                  if (widget.product == null)
                    _field(_openingStock, 'Opening offline stock (integer)',
                        validator: (value) {
                      final parsed = int.tryParse(value ?? '');
                      return parsed == null || parsed < 0
                          ? 'Enter a whole number ≥ 0'
                          : null;
                    }),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Prices include GST'),
                    value: _priceIncludesGst,
                    onChanged: (value) =>
                        setState(() => _priceIncludesGst = value ?? true),
                  ),
                  if (widget.product != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Archived'),
                      value: _archived,
                      onChanged: (value) => setState(() => _archived = value),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save')),
        ],
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    int maxLines = 1,
    String? Function(String?)? validator,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: [
            _cost,
            _mrp,
            _price,
            _discount,
            _gst,
            _openingStock,
          ].contains(controller)
              ? const TextInputType.numberWithOptions(decimal: true)
              : null,
          validator: validator,
          decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              isDense: true),
        ),
      );
}

class _StockAdjustmentDialog extends StatefulWidget {
  final int availableStock;
  final bool initialAddition;

  const _StockAdjustmentDialog({
    required this.availableStock,
    required this.initialAddition,
  });

  @override
  State<_StockAdjustmentDialog> createState() => _StockAdjustmentDialogState();
}

class _StockAdjustmentDialogState extends State<_StockAdjustmentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  late bool _addition = widget.initialAddition;

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Adjust offline stock'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: true, label: Text('Add'), icon: Icon(Icons.add)),
                ButtonSegment(
                    value: false,
                    label: Text('Remove'),
                    icon: Icon(Icons.remove)),
              ],
              selected: {_addition},
              onSelectionChanged: (value) =>
                  setState(() => _addition = value.first),
            ),
            const SizedBox(height: 8),
            Text('Current stock: ${widget.availableStock}'),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _quantity,
                    keyboardType: TextInputType.number,
                    validator: (value) => validateOfflineStockQuantity(
                      value,
                      availableStock: _addition ? null : widget.availableStock,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Whole-unit quantity',
                    ),
                  ),
                  TextFormField(
                    controller: _reason,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a reason for this stock change'
                        : null,
                    decoration:
                        const InputDecoration(labelText: 'Reason (required)'),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              final quantity = int.parse(_quantity.text.trim());
              Navigator.pop(context,
                  (_addition ? quantity : -quantity, _reason.text.trim()));
            },
            child: Text(_addition ? 'Add stock' : 'Remove stock'),
          ),
        ],
      );
}
