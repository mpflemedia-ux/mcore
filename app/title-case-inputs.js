/* title-case-inputs.js v4 — opt-in auto Title Case for master names only.
   Only inputs marked data-titlecase (emp-name, cf-name ×2, sf-name). Every other field keeps exactly what was typed.
   Runs on the input's own 'change' (document capture, so before the form's handlers) and only after a real
   keystroke/paste by the user (isTrusted input). No timer, no scan, no synthetic events.
   Word rules: an all-lowercase word gets a capital first letter; ALL-CAPS words stay ALL-CAPS (SDN, BHD, KWSP, CIMB);
   mixed-case words stay as typed (McDonald, AmBank); bin/binti/bt/bte/a/l/a/p stay exactly as typed. */
(function () {
  if (window.TCI) return;
  var KEEP = { bin: 1, binti: 1, bt: 1, bte: 1, 'a/l': 1, 'a/p': 1 };
  function word(w) {
    if (KEEP[w.toLowerCase()]) return w;
    if (w !== w.toLowerCase()) return w;           // ALL-CAPS or mixed case: as typed
    return w.charAt(0).toUpperCase() + w.slice(1);
  }
  function titleCase(s) {
    return String(s || '').replace(/[A-Za-zÀ-ɏ]+(?:\/[A-Za-z]+)?/g, function (t) {
      if (KEEP[t.toLowerCase()]) return t;
      return t.split('/').map(word).join('/');
    });
  }
  function on(el) { return el && el.nodeType === 1 && el.hasAttribute && el.hasAttribute('data-titlecase') && !el.readOnly && !el.disabled; }
  document.addEventListener('input', function (e) { if (e.isTrusted && on(e.target)) e.target._tcTyped = true; }, true);
  document.addEventListener('change', function (e) {
    var el = e.target;
    if (!on(el) || !el._tcTyped) return;
    el._tcTyped = false;
    var n = titleCase(el.value);
    if (n !== el.value) el.value = n;
  }, true);
  window.TCI = { titleCase: titleCase };
})();
