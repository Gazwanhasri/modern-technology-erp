import 'package:shared_preferences/shared_preferences.dart';

class InvoiceNumberGenerator {
  static const _yearKey = 'invoice_seq_year';
  static const _counterKey = 'invoice_seq_counter';

  static Future<String> nextNumber({
    String prefix = 'INV',
    int existingMaxForYear = 0,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final year = DateTime.now().year;
    final storedYear = prefs.getInt(_yearKey);
    final storedCounter = storedYear == year
        ? (prefs.getInt(_counterKey) ?? 0)
        : 0;

    final next =
        (storedCounter > existingMaxForYear
            ? storedCounter
            : existingMaxForYear) +
        1;
    await prefs.setInt(_yearKey, year);
    await prefs.setInt(_counterKey, next);

    final padded = next.toString().padLeft(4, '0');
    return '$prefix-$year-$padded';
  }
}
