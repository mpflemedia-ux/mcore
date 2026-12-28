/* do-sign-form.js — shared Delivery Order signing form: typed name, drawn signature, optional photo/PDF. EN/BM. v1 */
(function () {
  if (window.DOSignForm) return;
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function uid() { return crypto.randomUUID ? crypto.randomUUID() : Date.now().toString(36) + '-' + Math.random().toString(36).slice(2); }
  var css = '' +
    '.dosf{--f-text:var(--text,var(--psd-text));--f-sub:var(--text-2,var(--psd-muted-2));--f-line:var(--border,var(--psd-border));--f-bg:var(--bg-card,var(--psd-input-bg));--f-pri:var(--primary,var(--psd-primary));--f-on:var(--on-primary,var(--psd-on-primary));color:var(--f-text);min-width:0}' +
    '.dosf .dosf-l{display:block;font-size:13px;font-weight:600;margin:10px 0 4px;color:var(--f-text)}' +
    '.dosf .dosf-i{display:block;width:100%;box-sizing:border-box;min-height:40px;padding:9px 10px;border:1px solid var(--f-line);border-radius:8px;background:var(--f-bg);color:var(--f-text);font:inherit;font-size:16px}' +
    '.dosf textarea.dosf-i{min-height:64px;resize:vertical}.dosf canvas{display:block;width:100%;height:160px;border:1px dashed var(--f-line);border-radius:8px;touch-action:none;background:var(--dosf-paper)}' +
    '.dosf{--dosf-paper:white}.dosf [hidden]{display:none!important}.dosf .dosf-row{display:flex;flex-wrap:wrap;gap:8px;margin-top:8px;align-items:center}' +
    '.dosf .dosf-b{display:inline-flex;align-items:center;justify-content:center;min-height:40px;padding:8px 14px;border:1px solid var(--f-line);border-radius:8px;background:var(--f-bg);color:var(--f-text);font:inherit;font-size:14px;font-weight:600;white-space:nowrap;cursor:pointer;box-sizing:border-box}' +
    '.dosf .dosf-p{background:var(--f-pri);border-color:var(--f-pri);color:var(--f-on)}.dosf .dosf-b:disabled{opacity:.55;cursor:not-allowed}' +
    '.dosf .dosf-end{justify-content:flex-end;margin-top:14px}.dosf .dosf-e{color:var(--danger,var(--psd-danger));font-size:13px;margin-top:8px;overflow-wrap:anywhere}' +
    '.dosf .dosf-n{font-size:13px;color:var(--f-sub);overflow-wrap:anywhere;min-width:0}.dosf input[type=file]{display:none}';
  function addCss() { if (document.getElementById('do-sign-form-css')) return; var s = document.createElement('style'); s.id = 'do-sign-form-css'; s.textContent = css; document.head.appendChild(s); }
  var MIME = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', heic: 'image/heic', heif: 'image/heif', pdf: 'application/pdf' };
  function ext(f) {
    var e = (String(f.name || '').toLowerCase().match(/\.([a-z0-9]+)$/) || [])[1];
    if (e && MIME[e]) return e;
    var k = Object.keys(MIME).filter(function (x) { return MIME[x] === f.type; })[0];
    return k || '';
  }
  function shrink(f) {
    if (!/^image\/(jpeg|png|webp)$/i.test(f.type) || f.size <= 1572864) return Promise.resolve(f);
    return new Promise(function (res) {
      var u = URL.createObjectURL(f), im = new Image();
      im.onload = function () {
        var s = Math.min(1, 1600 / Math.max(im.width, im.height)), c = document.createElement('canvas');
        c.width = Math.round(im.width * s); c.height = Math.round(im.height * s);
        c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); URL.revokeObjectURL(u);
        c.toBlob(function (b) { res(b && b.size < f.size ? new File([b], 'attachment.jpg', { type: 'image/jpeg' }) : f); }, 'image/jpeg', 0.82);
      };
      im.onerror = function () { URL.revokeObjectURL(u); res(f); }; im.src = u;
    });
  }
  /* mount(el, {bm, slot, label, name, prefix, cancel, submit(data), error(e)}) */
  function mount(el, o) {
    addCss();
    function L(en, b) { return o.bm ? b : en; }
    var file = null, drawn = false, busy = false, up = {};
    el.innerHTML = '<div class="dosf">' +
      (o.slot === 'received' ? '<div class="dosf-n">' + esc(L('Signing as Received by also marks this delivery order as Delivered.', 'Tandatangan sebagai Diterima oleh juga menandakan pesanan penghantaran ini sebagai Dihantar.')) + '</div>' : '') +
      '<label class="dosf-l">' + esc(L('Full name', 'Nama penuh')) + '<input class="dosf-i" data-f="n" maxlength="120" autocomplete="name" value="' + esc(o.name || '') + '"></label>' +
      '<div class="dosf-l">' + esc(L('Draw your signature', 'Lukis tandatangan anda')) + '</div><canvas aria-label="' + esc(L('Draw your signature', 'Lukis tandatangan anda')) + '"></canvas>' +
      '<div class="dosf-row"><button type="button" class="dosf-b" data-f="clr">' + esc(L('Clear', 'Padam')) + '</button></div>' +
      '<label class="dosf-l">' + esc(L('Note (optional)', 'Nota (pilihan)')) + '<textarea class="dosf-i" data-f="t" maxlength="500"></textarea></label>' +
      '<div class="dosf-l">' + esc(L('Attachment (optional): photo or PDF', 'Lampiran (pilihan): gambar atau PDF')) + '</div>' +
      '<div class="dosf-row"><label class="dosf-b">' + esc(L('Camera', 'Kamera')) + '<input type="file" accept="image/*" capture="environment" data-f="cam"></label>' +
      '<label class="dosf-b">' + esc(L('Choose file', 'Pilih fail')) + '<input type="file" accept="image/jpeg,image/png,image/webp,image/heic,image/heif,application/pdf,.heic,.heif" data-f="file"></label></div>' +
      '<div class="dosf-row" data-f="att" hidden><span class="dosf-n" data-f="fn"></span><button type="button" class="dosf-b" data-f="rm">' + esc(L('Remove', 'Buang')) + '</button></div>' +
      '<div class="dosf-e" role="alert" data-f="e" hidden></div><div class="dosf-row dosf-end">' +
      (o.cancel ? '<button type="button" class="dosf-b" data-f="x">' + esc(L('Cancel', 'Batal')) + '</button>' : '') +
      '<button type="button" class="dosf-b dosf-p" data-f="ok">' + esc(L('Submit signature', 'Hantar tandatangan')) + '</button></div></div>';
    function q(k) { return el.querySelector('[data-f="' + k + '"]'); }
    var cv = el.querySelector('canvas'), c = cv.getContext('2d'), down = false, last = null;
    function clear() {
      var r = cv.getBoundingClientRect();
      cv.width = Math.round((r.width || 600) * 2); cv.height = Math.round((r.height || 160) * 2);
      c.fillStyle = 'white'; c.fillRect(0, 0, cv.width, cv.height);
      c.strokeStyle = 'black'; c.fillStyle = 'black'; c.lineWidth = 5; c.lineCap = 'round'; c.lineJoin = 'round'; drawn = false;
    }
    function pos(e) { var b = cv.getBoundingClientRect(); return { x: (e.clientX - b.left) * cv.width / b.width, y: (e.clientY - b.top) * cv.height / b.height }; }
    cv.addEventListener('pointerdown', function (e) {
      if (busy) return; down = true; last = pos(e); try { cv.setPointerCapture(e.pointerId); } catch (x) {}
      c.beginPath(); c.arc(last.x, last.y, 2.5, 0, 6.3); c.fill(); drawn = true; up.sig = null; e.preventDefault();
    });
    cv.addEventListener('pointermove', function (e) {
      if (!down) return; var p = pos(e); c.beginPath(); c.moveTo(last.x, last.y); c.lineTo(p.x, p.y); c.stroke(); last = p; e.preventDefault();
    });
    ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(function (k) { cv.addEventListener(k, function () { down = false; }); });
    clear();
    function err(m) { var e = q('e'); e.textContent = m || ''; e.hidden = !m; }
    function showFile() { q('att').hidden = !file; q('fn').textContent = file ? file.name : ''; up.att = null; }
    q('clr').onclick = function () { if (!busy) { clear(); up.sig = null; } };
    ['cam', 'file'].forEach(function (k) {
      q(k).onchange = function () {
        var f = (this.files || [])[0]; this.value = ''; if (!f || busy) return; err('');
        if (!ext(f)) return err(L('Choose a photo or a PDF file.', 'Pilih gambar atau fail PDF.'));
        if (f.size > 10485760) return err(L('File too large (max 10 MB).', 'Fail terlalu besar (maks 10 MB).'));
        file = f; showFile();
      };
    });
    q('rm').onclick = function () { if (!busy) { file = null; showFile(); } };
    if (o.cancel) q('x').onclick = function () { if (!busy) o.cancel(); };
    async function upload(kind, blob, e, type) {
      var p = o.prefix + kind + '-' + uid() + '.' + e;
      var r = await sb.storage.from('doc-files').upload(p, blob, { contentType: type, upsert: false });
      if (r.error) throw r.error;
      return p;
    }
    q('ok').onclick = async function () {
      if (busy) return;
      var n = q('n').value.trim(), t = q('t').value.trim();
      if (n.length < 2) return err(L('Please enter your full name.', 'Sila masukkan nama penuh anda.'));
      if (!drawn) return err(L('Please draw your signature first.', 'Sila lukis tandatangan anda dahulu.'));
      busy = true; err(''); var b = q('ok'); b.disabled = true; b.textContent = L('Sending…', 'Menghantar…');
      try {
        if (!up.sig) {
          var png = await new Promise(function (res, rej) { cv.toBlob(function (x) { x ? res(x) : rej(new Error('signature')); }, 'image/png'); });
          up.sig = await upload('sig', png, 'png', 'image/png');
        }
        if (file && !up.att) { var f = await shrink(file), e = ext(f); up.att = await upload('att', f, e, MIME[e]); }
        await o.submit({ name: n, note: t || null, path: up.sig, attach: up.att || null });
      } catch (e) {
        busy = false; b.disabled = false; b.textContent = L('Submit signature', 'Hantar tandatangan');
        err(o.error ? o.error(e) : String(e && e.message || e));
      }
    };
  }
  window.DOSignForm = { mount: mount, esc: esc };
})();
