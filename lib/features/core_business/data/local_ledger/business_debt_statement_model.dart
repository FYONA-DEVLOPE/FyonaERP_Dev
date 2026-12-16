import 'business_money.dart';

/// One debt document on the statement.
final class DebtStatementLine {
  const DebtStatementLine({
    required this.number,
    required this.date,
    required this.total,
    required this.paid,
    required this.remaining,
  });
  final String number;
  final String date;
  final BigInt total, paid, remaining;
}

/// One customer/supplier inside one currency.
final class DebtStatementParty {
  DebtStatementParty(this.id, this.name);
  final String id;
  final String name;
  final lines = <DebtStatementLine>[];
  BigInt total = BigInt.zero, paid = BigInt.zero, remaining = BigInt.zero;

  String get firstDate => lines.first.date;
  String get lastDate => lines.last.date;
}

/// Everything owed in one currency. Currencies are never mixed.
final class DebtStatementCurrency {
  DebtStatementCurrency(this.code);
  final String code;
  final parties = <DebtStatementParty>[];
  BigInt total = BigInt.zero, paid = BigInt.zero, remaining = BigInt.zero;

  int get documents => parties.fold(0, (n, p) => n + p.lines.length);
}

/// The printable debt statement: the rows of
/// `BusinessLedger.debtStatement`, grouped by currency then by party, with
/// exact totals in minor units. Pure — no database, no widgets.
final class DebtStatement {
  DebtStatement(List<Map<String, Object?>> rows) {
    final byCurrency = <String, DebtStatementCurrency>{};
    final byParty = <String, DebtStatementParty>{};
    final names = <String>{};
    for (final row in rows) {
      final code = row['currency'] as String;
      final partyId = row['party_id'] as String;
      final total = BigInt.from(row['total_minor'] as int);
      final paid = BigInt.from(row['paid_minor'] as int);
      final remaining = BigInt.from(row['remaining_minor'] as int);
      final currency = byCurrency.putIfAbsent(
        code,
        () => DebtStatementCurrency(code),
      );
      final party = byParty.putIfAbsent('$code\n$partyId', () {
        final added = DebtStatementParty(partyId, '${row['party'] ?? ''}');
        currency.parties.add(added);
        return added;
      });
      names.add(partyId);
      party.lines.add(
        DebtStatementLine(
          number: '${row['number'] ?? ''}',
          date: '${row['invoice_date'] ?? ''}',
          total: total,
          paid: paid,
          remaining: remaining,
        ),
      );
      party
        ..total += total
        ..paid += paid
        ..remaining += remaining;
      currency
        ..total += total
        ..paid += paid
        ..remaining += remaining;
    }
    currencies = byCurrency.values.toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    partyCount = names.length;
    documentCount = rows.length;
  }

  late final List<DebtStatementCurrency> currencies;
  late final int partyCount;
  late final int documentCount;

  bool get isEmpty => documentCount == 0;

  /// Major units with two decimals, as on the debt screens.
  static String money(BigInt minor) => BusinessMoney.displayTotal(minor);
}
