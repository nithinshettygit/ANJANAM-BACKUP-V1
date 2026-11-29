import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class OfflineInvoicePdf {
  const OfflineInvoicePdf._();

  static Future<Uint8List> generate(Map<String, dynamic> invoice) async {
    final theme = await _theme();
    final items = (invoice['offline_invoice_items'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: theme,
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    '${invoice['seller_legal_name'] ?? 'ANJANAM STORE'}',
                    style: pw.TextStyle(
                        fontSize: 17, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text('${invoice['seller_address'] ?? ''}'),
                  if (_text(invoice['seller_phone']) != null)
                    pw.Text('Phone: ${invoice['seller_phone']}'),
                  if (_text(invoice['seller_email']) != null)
                    pw.Text('Email: ${invoice['seller_email']}'),
                  if (_text(invoice['seller_gstin']) != null)
                    pw.Text('GSTIN: ${invoice['seller_gstin']}'),
                  pw.Text(
                      'State: ${invoice['seller_state_name']} (${invoice['seller_state_code']})'),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    invoice['gst_registered'] == true
                        ? 'TAX INVOICE'
                        : 'INVOICE',
                    style: pw.TextStyle(
                        fontSize: 17, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.Text('Invoice: ${invoice['invoice_number']}'),
                  pw.Text('Date: ${_date(invoice['invoice_date'])}'),
                  pw.Text('Status: ${invoice['invoice_status']}'),
                  pw.Text('Payment: ${invoice['payment_status']}'),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Bill to',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text(
                  _text(invoice['customer_name_invoice']) ??
                      _text(invoice['customer_name_original']) ??
                      'Walk-in customer',
                ),
                if (_text(invoice['customer_phone']) != null)
                  pw.Text('Phone: ${invoice['customer_phone']}'),
                if (_text(invoice['customer_email']) != null)
                  pw.Text('Email: ${invoice['customer_email']}'),
                if (_text(invoice['customer_gstin']) != null)
                  pw.Text('GSTIN: ${invoice['customer_gstin']}'),
                if (_text(invoice['customer_address_invoice']) != null ||
                    _text(invoice['customer_address_original']) != null)
                  pw.Text(
                    '${_text(invoice['customer_address_invoice']) ?? invoice['customer_address_original']}',
                  ),
                pw.Text(
                    'Place of supply: ${invoice['customer_state_name']} (${invoice['customer_state_code']})'),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Item / HSN',
              'Qty',
              'Rate',
              'Discount',
              'Taxable',
              'GST',
              'CGST',
              'SGST',
              'IGST',
              'Total',
            ],
            data: items.map((item) {
              final name =
                  '${item['product_name']}\nHSN ${item['hsn_code'] ?? '—'}';
              return [
                name,
                '${item['quantity']}',
                _money(item['unit_price']),
                _money(item['discount_amount']),
                _money(item['taxable_value']),
                '${item['gst_rate']}%',
                _money(item['cgst_amount']),
                _money(item['sgst_amount']),
                _money(item['igst_amount']),
                _money(item['line_total']),
              ];
            }).toList(),
            headerStyle:
                pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7),
            cellStyle: const pw.TextStyle(fontSize: 7),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.center,
            columnWidths: const {
              0: pw.FlexColumnWidth(2.2),
              1: pw.FlexColumnWidth(0.55),
              2: pw.FlexColumnWidth(0.8),
              3: pw.FlexColumnWidth(0.8),
              4: pw.FlexColumnWidth(0.8),
              5: pw.FlexColumnWidth(0.5),
              6: pw.FlexColumnWidth(0.65),
              7: pw.FlexColumnWidth(0.65),
              8: pw.FlexColumnWidth(0.65),
              9: pw.FlexColumnWidth(0.85),
            },
          ),
          pw.SizedBox(height: 14),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.SizedBox(
              width: 250,
              child: pw.Column(
                children: [
                  _summaryRow('Subtotal', invoice['subtotal']),
                  _summaryRow('Discount', invoice['discount_total']),
                  _summaryRow('Taxable value', invoice['taxable_total']),
                  _summaryRow('CGST', invoice['cgst_total']),
                  _summaryRow('SGST', invoice['sgst_total']),
                  _summaryRow('IGST', invoice['igst_total']),
                  pw.Divider(),
                  _summaryRow('Total', invoice['grand_total'], bold: true),
                  _summaryRow('Paid', invoice['amount_paid']),
                  _summaryRow('Balance due', invoice['amount_due'], bold: true),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 18),
          pw.Text('Payment method: ${invoice['payment_method']}'),
          ...(invoice['offline_invoice_payments'] as List? ?? const []).map(
            (payment) {
              final row = Map<String, dynamic>.from(payment as Map);
              return pw.Text(
                'Received ${_money(row['amount'])} by ${row['payment_method']}'
                '${_text(row['reference']) == null ? '' : ' · ${row['reference']}'}'
                ' · ${_date(row['created_at'])}',
              );
            },
          ),
          if (_text(invoice['cancellation_reason']) != null)
            pw.Text('Cancellation: ${invoice['cancellation_reason']}'),
          pw.SizedBox(height: 24),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              children: [
                pw.SizedBox(width: 180, child: pw.Divider()),
                pw.Text('Authorised signatory'),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Center(
              child: pw.Text(
                  'Offline sales invoice · ${invoice['invoice_number']}')),
        ],
      ),
    );
    return document.save();
  }

  static Future<Uint8List> generateCreditNote(
    Map<String, dynamic> invoice,
    Map<String, dynamic> creditNote,
  ) async {
    final theme = await _theme();
    final items = (creditNote['offline_credit_note_items'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: theme,
        build: (_) => [
          pw.Text(
            '${invoice['seller_legal_name'] ?? 'ANJANAM STORE'}',
            style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('${invoice['seller_address'] ?? ''}'),
          if (_text(invoice['seller_gstin']) != null)
            pw.Text('GSTIN: ${invoice['seller_gstin']}'),
          pw.Text(
              'State: ${invoice['seller_state_name']} (${invoice['seller_state_code']})'),
          pw.SizedBox(height: 18),
          pw.Text('CREDIT NOTE',
              style:
                  pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.Text('Credit note: ${creditNote['credit_note_number']}'),
          pw.Text('Date: ${_date(creditNote['created_at'])}'),
          pw.Text('Against invoice: ${invoice['invoice_number']}'),
          pw.Text('Reason: ${creditNote['reason']}'),
          pw.SizedBox(height: 12),
          pw.Text(
            'Customer: ${_text(invoice['customer_name_invoice']) ?? _text(invoice['customer_name_original']) ?? 'Walk-in customer'}',
          ),
          if (_text(invoice['customer_gstin']) != null)
            pw.Text('Customer GSTIN: ${invoice['customer_gstin']}'),
          if (_text(invoice['customer_address_invoice']) != null ||
              _text(invoice['customer_address_original']) != null)
            pw.Text(
              '${_text(invoice['customer_address_invoice']) ?? invoice['customer_address_original']}',
            ),
          pw.Text(
              'Place of supply: ${invoice['customer_state_name']} (${invoice['customer_state_code']})'),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Item / HSN',
              'Qty',
              'Taxable',
              'CGST',
              'SGST',
              'IGST',
              'Credit amount'
            ],
            data: items.map((item) {
              final source = item['offline_invoice_items'] as Map?;
              return [
                '${source?['product_name'] ?? ''}\nHSN ${source?['hsn_code'] ?? '—'}',
                '${item['quantity']}',
                _money(item['taxable_value']),
                _money(item['cgst_amount']),
                _money(item['sgst_amount']),
                _money(item['igst_amount']),
                _money(item['total_amount']),
              ];
            }).toList(),
            headerStyle:
                pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 14),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Credit total: ₹${_money(creditNote['total_amount'])}',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 24),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              children: [
                pw.SizedBox(width: 180, child: pw.Divider()),
                pw.Text('Authorised signatory'),
              ],
            ),
          ),
        ],
      ),
    );
    return document.save();
  }

  static pw.Widget _summaryRow(String label, dynamic amount,
      {bool bold = false}) {
    final style = pw.TextStyle(
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text('₹${_money(amount)}', style: style),
        ],
      ),
    );
  }

  static Future<pw.ThemeData> _theme() async {
    final regular =
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bold =
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    final fallback = <pw.Font>[
      pw.Font.ttf(
          await rootBundle.load('assets/fonts/NotoSansKannada-Regular.ttf')),
      pw.Font.ttf(
          await rootBundle.load('assets/fonts/NotoSansDevanagari-Regular.ttf')),
    ];
    return pw.ThemeData.withFont(
        base: regular, bold: bold, fontFallback: fallback);
  }

  static String _money(dynamic amount) {
    final value =
        amount is num ? amount.toDouble() : double.tryParse('$amount') ?? 0;
    return value.toStringAsFixed(2);
  }

  static String? _text(dynamic value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static String _date(dynamic value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    if (date == null) return '$value';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
