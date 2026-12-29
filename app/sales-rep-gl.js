/* M-Core Sales Report: revenue posted straight to GL revenue accounts (e.g. bank recon journals).
   Returns {total, count}: total = credit - debit on chart_of_accounts.account_type='revenue' lines of
   posted, not deleted, not voided journal entries in [from, to] for the current tenant, excluding
   journals that come from invoices / POS / credit notes (already counted by the invoice + POS legs,
   or originating from them). Read-only. On any error returns {total:0,count:0} so the report is unchanged. */
(function () {
  if (window._salesRepGlRevenue) return;
  var EXCLUDE = { invoices: 1, invoice_payments: 1, payments: 1, pos_transactions: 1, pos_refund: 1, pos_refunds: 1, credit_notes: 1, slc_orders: 1, slc_payments: 1 };
  async function pageAll(build) {
    var out = [], step = 1000;
    for (var from = 0; from < 200000; from += step) {
      var r = await build().range(from, from + step - 1);
      if (r.error) throw r.error;
      var rows = r.data || [];
      out = out.concat(rows);
      if (rows.length < step) break;
    }
    return out;
  }
  window._salesRepGlRevenue = async function (from, to) {
    var none = { total: 0, count: 0 };
    try {
      var tid = APP && APP.tenant && APP.tenant.id;
      if (!tid || !from || !to) return none;
      var accs = await pageAll(function () {
        return sb.from('chart_of_accounts').select('id').eq('tenant_id', tid).eq('account_type', 'revenue').order('id');
      });
      if (!accs.length) return none;
      var ids = accs.map(function (a) { return a.id; });
      var lines = await pageAll(function () {
        return sb.from('journal_lines')
          .select('debit_amt,credit_amt,journal_entries!inner(source_table,status,deleted_at,voided_at,entry_date)')
          .eq('tenant_id', tid)
          .in('account_id', ids)
          .eq('journal_entries.tenant_id', tid)
          .is('journal_entries.deleted_at', null)
          .is('journal_entries.voided_at', null)
          .gte('journal_entries.entry_date', from)
          .lte('journal_entries.entry_date', to)
          .order('id');
      });
      var total = 0, count = 0;
      lines.forEach(function (l) {
        var e = l.journal_entries || {};
        if (e.status && String(e.status).toLowerCase() !== 'posted') return;
        var src = e.source_table ? String(e.source_table) : '';
        if (EXCLUDE[src]) return;
        total += Number(l.credit_amt || 0) - Number(l.debit_amt || 0);
        count++;
      });
      return { total: Math.round(total * 100) / 100, count: count };
    } catch (err) {
      try { console.warn('_salesRepGlRevenue', err); } catch (x) {}
      return none;
    }
  };
})();
