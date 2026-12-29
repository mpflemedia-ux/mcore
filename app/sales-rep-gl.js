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
  // Other / non-operating income is not sales. Decide by class and name, never by code:
  // e.g. 4100 is "Sales Revenue" for some tenants and "Other Income" for others.
  var OTHER_INCOME = /\b(other|sundry|misc|miscellaneous|non[\s-]?operating)[\s-]+(incomes?|revenues?|receipts?)\b|\bnon[\s-]?operating\b|\b(interest|dividend|dividends|rental|passive)\s+(income|revenue|received)\b|\b(pendapatan|hasil|penghasilan)\s+(lain|lain[-\s]?lain|bukan\s+operasi|faedah|hibah|sewa|dividen)\b|\bbukan\s+operasi\b|\blain[-\s]lain\s+(pendapatan|hasil)\b/i;
  function excludeOtherIncome(accs) {
    var byId = {};
    accs.forEach(function (a) { byId[String(a.id)] = a; });
    function isOther(a) {
      var seen = {}, cur = a;
      while (cur && !seen[String(cur.id)]) {
        seen[String(cur.id)] = 1;
        var cls = String(cur.account_class || '').toLowerCase().replace(/[\s-]+/g, '_');
        if (cls === 'other_income' || cls === 'other_revenue' || cls === 'non_operating' || cls === 'non_operating_income' || cls === 'non_operating_revenue') return true;
        var names = (String(cur.name_en || '') + ' | ' + String(cur.name_bm || '')).replace(/[\u2010-\u2015]/g, '-');
        if (OTHER_INCOME.test(names)) return true;
        cur = cur.parent_id ? byId[String(cur.parent_id)] : null;
      }
      return false;
    }
    return accs.filter(function (a) { return !isOther(a); });
  }
  window._salesRepGlRevenue = async function (from, to) {
    var none = { total: 0, count: 0 };
    try {
      var tid = APP && APP.tenant && APP.tenant.id;
      if (!tid || !from || !to) return none;
      var accs = await pageAll(function () {
        return sb.from('chart_of_accounts').select('id,parent_id,name_en,name_bm,account_class').eq('tenant_id', tid).eq('account_type', 'revenue').order('id');
      });
      accs = excludeOtherIncome(accs);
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
