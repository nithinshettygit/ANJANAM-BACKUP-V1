import 'package:ecommerce_app/admin/offline_sales/offline_sale_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OfflineLineCalculation', () {
    test(
        'extracts inclusive GST after product discount and splits intrastate tax',
        () {
      final result = OfflineLineCalculation.calculate(
        quantity: 1,
        unitPrice: 118,
        discountPercent: 10,
        gstRate: 18,
        priceIncludesGst: true,
        gstRegistered: true,
        taxable: true,
        intraState: true,
      );

      expect(result.subtotal, 118);
      expect(result.discount, 11.8);
      expect(result.taxableValue, 90);
      expect(result.cgst, 8.1);
      expect(result.sgst, 8.1);
      expect(result.igst, 0);
      expect(result.grandTotal, 106.2);
    });

    test('adds GST to an exclusive price for an interstate sale', () {
      final result = OfflineLineCalculation.calculate(
        quantity: 2,
        unitPrice: 100,
        discountPercent: 0,
        gstRate: 18,
        priceIncludesGst: false,
        gstRegistered: true,
        taxable: true,
        intraState: false,
      );

      expect(result.taxableValue, 200);
      expect(result.cgst, 0);
      expect(result.sgst, 0);
      expect(result.igst, 36);
      expect(result.grandTotal, 236);
    });

    test('does not collect GST when the seller is not registered', () {
      final result = OfflineLineCalculation.calculate(
        quantity: 1,
        unitPrice: 100,
        discountPercent: 5,
        gstRate: 18,
        priceIncludesGst: true,
        gstRegistered: false,
        taxable: true,
        intraState: true,
      );

      expect(result.taxableValue, 95);
      expect(result.totalTax, 0);
      expect(result.grandTotal, 95);
    });
  });
}
