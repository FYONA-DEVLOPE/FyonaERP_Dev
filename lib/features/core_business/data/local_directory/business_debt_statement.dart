part of 'directory_database.dart';

/// Rows of the printable debt statement (owner 16-12): every debt document
/// of one side of the branch — all customers, all suppliers, or one party —
/// whose date falls in the period. The same documents and the same amounts
/// as the debt screens ([BusinessLedger.debts]); nothing is converted
/// between currencies.
extension BusinessDebtStatementRows on BusinessLedger {
  Future<List<Map<String, Object?>>> debtStatement(
    BusinessLedgerAccess access,
    DirectoryPartyKind kind, {
    DirectoryPartyReference? party,
    String? dateFrom,
    String? dateTo,
  }) {
    final branch = _branch(access, BusinessLedgerAction.readDebt);
    if (!access.directory.canRead(kind)) throw const DirectoryAccessDenied();
    if (party != null) {
      if (party.kind != kind) throw ArgumentError('Party of another kind');
      _partyScope(access, party);
    }
    final start = _reportDay(dateFrom), end = _reportDay(dateTo);
    if (start != null && end != null && start.compareTo(end) > 0) {
      throw const FormatException('Invalid report period');
    }
    return _directory._transaction(
      (txn) => txn.rawQuery(
        '''
        WITH documents AS (
          SELECT branch_id, party_id, id, number, invoice_date, currency,
            total_minor, paid_minor, created_us,
            MAX(0, total_minor - paid_minor) AS remaining_minor
          FROM ${BusinessLedger._debts}
          WHERE branch_id = ? AND kind = ? AND cancelled_us IS NULL
          UNION ALL
          SELECT branch_id, party_id, id, number, date, currency,
            total_minor, paid_minor, created_us, balance_minor
          FROM $_commerceInvoices
          WHERE branch_id = ? AND party_kind = ? AND party_id IS NOT NULL
            AND deleted_us IS NULL AND status NOT IN ('draft','cancelled')
        )
        SELECT p.id AS party_id, p.name AS party, d.id, d.number,
          d.invoice_date, d.currency, d.total_minor, d.paid_minor,
          d.remaining_minor
        FROM documents d JOIN ${DirectoryDatabase._table} p
          ON p.branch_id = d.branch_id AND p.kind = ? AND p.id = d.party_id
        WHERE 1 = 1
          ${party == null ? '' : 'AND p.id = ?'}
          ${start == null ? '' : 'AND d.invoice_date >= ?'}
          ${end == null ? '' : 'AND d.invoice_date <= ?'}
        ORDER BY p.folded_name, p.id, d.invoice_date, d.created_us, d.id
        ''',
        [
          branch,
          kind.name,
          branch,
          kind.name,
          kind.name,
          if (party != null) party.id,
          ?start,
          ?end,
        ],
      ),
    );
  }
}
