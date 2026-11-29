import 'package:ecommerce_app/admin/offline_sales/offline_invoice_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const invoice = <String, dynamic>{
    'invoice_number': 'OFF-0000001',
    'invoice_date': '2026-10-28T10:00:00Z',
    'invoice_status': 'completed',
    'payment_method': 'cash',
    'payment_status': 'paid',
    'amount_paid': 118,
    'amount_due': 0,
    'customer_name_original': 'Test customer',
    'customer_name_invoice': 'Test customer',
    'offline_invoice_payments': [],
    'customer_state_name': 'Kerala',
    'customer_state_code': '32',
    'seller_legal_name': 'ANJANAM STORE',
    'seller_address': 'MUGU, Kasaragod, Kerala',
    'seller_state_name': 'Kerala',
    'seller_state_code': '32',
    'gst_registered': true,
    'subtotal': 118,
    'discount_total': 0,
    'taxable_total': 100,
    'cgst_total': 9,
    'sgst_total': 9,
    'igst_total': 0,
    'grand_total': 118,
    'offline_invoice_items': [
      {
        'product_name': 'Invoice PDF test',
        'quantity': 1,
        'unit_price': 118,
        'discount_amount': 0,
        'hsn_code': '1234',
        'gst_rate': 18,
        'taxable_value': 100,
        'cgst_amount': 9,
        'sgst_amount': 9,
        'igst_amount': 0,
        'line_total': 118,
      },
    ],
  };

  test('generates invoice PDF bytes from immutable offline invoice snapshots',
      () async {
    final bytes = await OfflineInvoicePdf.generate(invoice);

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('generates a credit note PDF from its invoice snapshots', () async {
    final bytes = await OfflineInvoicePdf.generateCreditNote(
      invoice,
      const {
        'credit_note_number': 'CN-0000001',
        'created_at': '2026-10-29T10:00:00Z',
        'reason': 'Accepted return',
        'total_amount': 118,
        'offline_credit_note_items': [
          {
            'quantity': 1,
            'taxable_value': 100,
            'cgst_amount': 9,
            'sgst_amount': 9,
            'igst_amount': 0,
            'total_amount': 118,
            'offline_invoice_items': {
              'product_name': 'Invoice PDF test',
              'hsn_code': '1234',
            },
          },
        ],
      },
    );

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
