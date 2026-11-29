String? validateOfflineHsn(String? value, {required bool isRequired}) {
  final hsn = value?.trim() ?? '';
  if (hsn.isEmpty) {
    return isRequired ? 'HSN is required for taxable products' : null;
  }
  if (!RegExp(r'^(?:[0-9]{4}|[0-9]{6}|[0-9]{8})$').hasMatch(hsn)) {
    return 'Enter a numeric HSN with 4, 6 or 8 digits';
  }
  return null;
}

String? validateOfflineNumber(String? value, {double? maximum}) {
  if (value == null || value.trim().isEmpty) return 'Required';
  final number = double.tryParse(value.trim());
  if (number == null || !number.isFinite || number < 0) {
    return 'Enter a non-negative number';
  }
  if (maximum != null && number > maximum) {
    return 'Enter a number no greater than $maximum';
  }
  return null;
}

String? validateOfflineMrp(
  String? value, {
  required String offlineSellingPrice,
}) {
  final numberError = validateOfflineNumber(value);
  if (numberError != null) return numberError;
  final mrp = double.parse(value!.trim());
  final sellingPrice = double.tryParse(offlineSellingPrice.trim());
  if (mrp > 0 &&
      sellingPrice != null &&
      sellingPrice.isFinite &&
      sellingPrice > mrp) {
    return 'MRP must be at least the offline selling price';
  }
  return null;
}

String? validateOfflineStockQuantity(
  String? value, {
  int? availableStock,
}) {
  final quantity = int.tryParse(value?.trim() ?? '');
  if (quantity == null || quantity <= 0) {
    return 'Enter a whole-unit quantity greater than 0';
  }
  if (availableStock != null && quantity > availableStock) {
    return 'Only $availableStock units are available';
  }
  return null;
}
