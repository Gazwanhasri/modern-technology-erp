import 'package:shared_preferences/shared_preferences.dart';

enum ErpCurrency { usd, lbp }

/// Pure integer USD/LBP currency helpers (no floating-point money math).
class CurrencyService {
  static const _rateKey = 'exchange_rate_lbp_per_usd';
  static const int defaultRateLbpPerUsd = 89500;

  static Future<int> loadRate() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_rateKey);
    return (saved != null && saved > 0) ? saved : defaultRateLbpPerUsd;
  }

  static Future<void> saveRate(int lbpPerUsd) async {
    if (lbpPerUsd <= 0) {
      throw ArgumentError.value(lbpPerUsd, 'lbpPerUsd', 'Must be positive');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_rateKey, lbpPerUsd);
  }

  /// Converts USD cents (e.g. 12550 = $125.50) to whole LBP integer.
  static int usdCentsToLbp(int usdCents, int rateLbpPerUsd) {
    return (usdCents * rateLbpPerUsd) ~/ 100;
  }

  /// Converts whole LBP integer to USD cents.
  static int lbpToUsdCents(int lbpAmount, int rateLbpPerUsd) {
    if (rateLbpPerUsd <= 0) return 0;
    return (lbpAmount * 100) ~/ rateLbpPerUsd;
  }

  static String formatUsd(int cents) {
    final negative = cents < 0;
    final abs = cents.abs();
    final dollars = abs ~/ 100;
    final rem = (abs % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}\$$dollars.$rem';
  }

  static String formatLbp(int amount) {
    final negative = amount < 0;
    final digits = amount.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      buf.write(digits[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write(',');
    }
    return '${negative ? '-' : ''}$buf ل.ل';
  }
}
