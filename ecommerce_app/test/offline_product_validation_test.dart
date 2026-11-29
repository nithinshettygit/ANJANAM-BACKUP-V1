import 'package:ecommerce_app/admin/offline_sales/offline_product_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts 4, 6 and 8 digit HSN values', () {
    expect(validateOfflineHsn('1234', isRequired: true), isNull);
    expect(validateOfflineHsn('123456', isRequired: true), isNull);
    expect(validateOfflineHsn('12345678', isRequired: true), isNull);
  });

  test('rejects alphabetic or incorrectly sized HSN values', () {
    expect(validateOfflineHsn('as33', isRequired: true), isNotNull);
    expect(validateOfflineHsn('12345', isRequired: true), isNotNull);
  });

  test('requires an HSN only for taxable products', () {
    expect(validateOfflineHsn('', isRequired: false), isNull);
    expect(validateOfflineHsn('', isRequired: true), isNotNull);
  });

  test('validates finite non-negative prices and percentage limits', () {
    expect(validateOfflineNumber('0'), isNull);
    expect(validateOfflineNumber('12.50'), isNull);
    expect(validateOfflineNumber('-1'), isNotNull);
    expect(validateOfflineNumber('NaN'), isNotNull);
    expect(validateOfflineNumber('Infinity'), isNotNull);
    expect(validateOfflineNumber('100', maximum: 100), isNull);
    expect(validateOfflineNumber('100.1', maximum: 100), isNotNull);
  });

  test('requires MRP to cover the offline selling price when specified', () {
    expect(
      validateOfflineMrp('120', offlineSellingPrice: '100'),
      isNull,
    );
    expect(
      validateOfflineMrp('90', offlineSellingPrice: '100'),
      isNotNull,
    );
    expect(
      validateOfflineMrp('0', offlineSellingPrice: '100'),
      isNull,
    );
  });

  test('validates positive whole stock quantities and available stock', () {
    expect(validateOfflineStockQuantity('1'), isNull);
    expect(validateOfflineStockQuantity('0'), isNotNull);
    expect(validateOfflineStockQuantity('1.5'), isNotNull);
    expect(
      validateOfflineStockQuantity('3', availableStock: 2),
      isNotNull,
    );
    expect(
      validateOfflineStockQuantity('2', availableStock: 2),
      isNull,
    );
  });
}
