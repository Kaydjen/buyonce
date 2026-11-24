import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../domain/models/money.dart';

/// "32.90 ₴" in the language's own style; the digits come from the currency.
String formatMoney(Money money, String locale) {
  final digits = currencyDigits(money.currency);
  var scale = 1;
  for (var i = 0; i < digits; i++) {
    scale *= 10;
  }
  return NumberFormat.simpleCurrency(
    locale: locale,
    name: money.currency,
    decimalDigits: digits,
  ).format(money.minor / scale);
}

String moneyText(BuildContext context, Money money) =>
    formatMoney(money, Localizations.localeOf(context).toString());
