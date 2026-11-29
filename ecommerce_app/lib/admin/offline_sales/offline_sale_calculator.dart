class OfflineLineCalculation {
  final double subtotal;
  final double discount;
  final double taxableValue;
  final double cgst;
  final double sgst;
  final double igst;
  final double grandTotal;

  const OfflineLineCalculation({
    required this.subtotal,
    required this.discount,
    required this.taxableValue,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.grandTotal,
  });

  double get totalTax => cgst + sgst + igst;

  factory OfflineLineCalculation.calculate({
    required int quantity,
    required double unitPrice,
    required double discountPercent,
    required double gstRate,
    required bool priceIncludesGst,
    required bool gstRegistered,
    required bool taxable,
    required bool intraState,
  }) {
    double roundMoney(double value) => (value * 100).roundToDouble() / 100;

    final subtotal = roundMoney(unitPrice * quantity);
    final discount = roundMoney(subtotal * discountPercent / 100);
    final afterDiscount = subtotal - discount;
    final rate = gstRegistered && taxable ? gstRate : 0.0;
    final taxableValue = priceIncludesGst && rate > 0
        ? roundMoney(afterDiscount / (1 + rate / 100))
        : afterDiscount;
    final tax = rate == 0
        ? 0.0
        : priceIncludesGst
            ? afterDiscount - taxableValue
            : roundMoney(taxableValue * rate / 100);
    final cgst = intraState ? roundMoney(tax / 2) : 0.0;
    final sgst = intraState ? roundMoney(tax - cgst) : 0.0;
    final igst = intraState ? 0.0 : tax;
    final total = priceIncludesGst ? afterDiscount : taxableValue + tax;

    return OfflineLineCalculation(
      subtotal: subtotal,
      discount: discount,
      taxableValue: taxableValue,
      cgst: cgst,
      sgst: sgst,
      igst: igst,
      grandTotal: roundMoney(total),
    );
  }
}
