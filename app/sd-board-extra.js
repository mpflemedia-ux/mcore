/* M-Core Service Desk - admin board: Export CSV menu. "Open requests" = the existing export (unchanged);
   "Closed & delivered" = tickets delivered or closed within a date range (this month / last month / custom),
   same columns plus delivered_at and closed_at. Loaded on demand by sd-board.js. */
(function () {
  var SD = window.SD; if (!SD || SD.csvMenu) return;
  function klDate(iso) { return iso ? new Date(new Date(iso).getTime() + 8 * 3600000).toISOString().slice(0, 10) : ''; }
  function monthRange(off) {
    var t = SD.today(), y = +t.slice(0, 4), m = +t.slice(5, 7) - 1 + off;
    var a = new Date(Date.UTC(y, m, 1)), b = new Date(Date.UTC(y, m + 1, 0));
    return [a.toISOString().slice(0, 10), b.toISOString().slice(0, 10)];
  }
  function cell(v) { return '"' + String(v == null ? '' : v).replace(/"/g, '""') + '"'; }
  function save(lines, name) {
    var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['\ufeff' + lines.map(function (l) { return l.map(cell).join(','); }).join('\n')], { type: 'text/csv;charset=utf-8' }));
    a.download = name; document.body.appendChild(a); a.click(); a.remove();
  }
  function dl(btn, from, to) {
    if (!from || !to || from > to) { SD.toast(SD.L('Choose a valid date range.', 'Pilih julat tarikh yang sah.'), 'error'); return; }
    btn.disabled = true;
    var S = SD.boardState || { tn: {}, names: {} };
    var a = new Date(from + 'T00:00:00+08:00').toISOString(), b = new Date(to + 'T23:59:59.999+08:00').toISOString();
    sb.from('service_requests').select('*').is('deleted_at', null).in('status', ['delivered', 'closed'])
      .or('and(delivered_at.gte.' + a + ',delivered_at.lte.' + b + '),and(closed_at.gte.' + a + ',closed_at.lte.' + b + ')')
      .order('delivered_at', { ascending: false }).limit(2000)
      .then(function (r) {
        if (r.error) throw r.error;
        var rows = (r.data || []).filter(function (x) {
          var d = klDate(x.delivered_at), c = klDate(x.closed_at);
          return (d && d >= from && d <= to) || (c && c >= from && c <= to);
        });
        return SD.names(rows.map(function (x) { return x.assigned_to; })).then(function (n) {
          var tn = S.tn || {};
          var lines = [['ref_no', 'client', 'service', 'title', 'status', 'priority', 'created_at', 'sla_due', 'assigned', 'delivered_at', 'closed_at']].concat(rows.map(function (x) {
            var d = SD.due(x);
            return [x.ref_no, tn[x.tenant_id] || '', SD.svcName(x.service_code), x.title, x.status, x.priority, x.created_at, d ? d.toISOString() : '', n[x.assigned_to] || S.names[x.assigned_to] || '', x.delivered_at || '', x.closed_at || ''];
          }));
          save(lines, 'service-desk-closed-' + from + '_' + to + '.csv');
          SD.toast(SD.L(rows.length + ' rows exported', rows.length + ' baris dieksport'), 'success');
          var box = document.getElementById('sd-csv-menu'); if (box) box.remove();
        });
      }).catch(function (e) { SD.toast(SD.err(e), 'error'); }).then(function () { btn.disabled = false; });
  }
  SD.csvMenu = function (openExport) {
    var old = document.getElementById('sd-csv-menu'); if (old) { old.remove(); return; }
    var L = SD.L, mr = monthRange(0);
    var html = '<div class="modal-overlay active" id="sd-csv-menu"><div class="modal-box" style="max-width:440px">' +
      '<div class="modal-box-header"><i class="ti ti-download"></i> ' + L('Export CSV', 'Eksport CSV') + '</div>' +
      '<div class="modal-box-body">' +
      '<button type="button" class="btn btn-outline" id="sd-csv-open" style="width:100%;justify-content:center;min-height:44px;margin-bottom:12px"><i class="ti ti-inbox"></i> ' + L('Open requests (as shown)', 'Permohonan terbuka (seperti dipapar)') + '</button>' +
      '<b style="display:block;font-size:14px;margin-bottom:6px">' + L('Closed & delivered requests', 'Permohonan ditutup & dihantar') + '</b>' +
      '<div class="cob-chips" id="sd-csv-r" style="margin-bottom:8px"><button type="button" class="cob-chip on" data-r="tm">' + L('This month', 'Bulan ini') + '</button><button type="button" class="cob-chip" data-r="lm">' + L('Last month', 'Bulan lepas') + '</button><button type="button" class="cob-chip" data-r="cu">' + L('Custom', 'Pilih tarikh') + '</button></div>' +
      '<div class="row" id="sd-csv-d" style="gap:8px;flex-wrap:wrap"><label class="grow" style="min-width:0;flex:1 1 130px"><span class="cob-xs">' + L('From', 'Dari') + '</span><input type="date" class="form-input" id="sd-csv-a" value="' + mr[0] + '" style="width:100%;max-width:100%;min-width:0"></label>' +
      '<label class="grow" style="min-width:0;flex:1 1 130px"><span class="cob-xs">' + L('To', 'Hingga') + '</span><input type="date" class="form-input" id="sd-csv-b" value="' + mr[1] + '" style="width:100%;max-width:100%;min-width:0"></label></div>' +
      '<div class="cob-xs" style="margin-top:6px">' + L('Includes requests delivered or closed within the range, all clients.', 'Termasuk permohonan yang dihantar atau ditutup dalam julat, semua klien.') + '</div></div>' +
      '<div class="modal-box-footer"><button type="button" class="btn btn-outline" id="sd-csv-x">' + L('Cancel', 'Batal') + '</button><button type="button" class="btn btn-primary" id="sd-csv-go"><i class="ti ti-download"></i> ' + L('Download', 'Muat turun') + '</button></div></div></div>';
    document.body.insertAdjacentHTML('beforeend', html);
    var box = document.getElementById('sd-csv-menu'), A = box.querySelector('#sd-csv-a'), B = box.querySelector('#sd-csv-b');
    box.querySelector('#sd-csv-x').onclick = function () { box.remove(); };
    box.onclick = function (e) { if (e.target === box) box.remove(); };
    box.querySelector('#sd-csv-open').onclick = function () { box.remove(); openExport(); };
    box.querySelectorAll('[data-r]').forEach(function (c) { c.onclick = function () {
      box.querySelectorAll('[data-r]').forEach(function (x) { x.classList.remove('on'); }); c.classList.add('on');
      if (c.dataset.r !== 'cu') { var r = monthRange(c.dataset.r === 'lm' ? -1 : 0); A.value = r[0]; B.value = r[1]; }
      else A.focus();
    }; });
    [A, B].forEach(function (i) { i.onchange = function () { box.querySelectorAll('[data-r]').forEach(function (x) { x.classList.toggle('on', x.dataset.r === 'cu'); }); }; });
    box.querySelector('#sd-csv-go').onclick = function () { dl(this, A.value, B.value); };
  };
  SD.csvClosedRange = monthRange;
})();
