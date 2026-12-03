(function(){
function fromApp(){
  var t=window.APP&&APP.tenant; if(!t) return '';
  var cfg=t.config||{};
  var cp=cfg.company_profile||{};
  return String(t.invoice_terms||cp.invoice_terms||'').trim();
}
function isInvoiceDoc(doc){
  var t=(doc.textContent||'');
  if(/payment voucher|baucar bayaran|payslip|slip gaji|penyata gaji|purchase order|pesanan belian|quotation|sebut harga|disbursement|penyaluran/i.test(t))
    return false;
  return /\binvoice\b|\binvois\b/i.test(t);
}
var cached='';
function paint(){
  document.querySelectorAll('.pdoc').forEach(function(doc){
    if(!isInvoiceDoc(doc)){
      doc.querySelectorAll('.pdoc-inv-terms').forEach(function(n){ n.remove(); });
      return;
    }
    var txt=cached||fromApp();
    if(!txt) return;
    if(doc.querySelector('.pdoc-inv-terms')) return;
    var el=document.createElement('div');
    el.className='pdoc-inv-terms';
    el.style.cssText='padding:12px 24px 0;font-size:12px;line-height:1.55;color:#334155;white-space:pre-wrap';
    el.textContent=txt;
    var note=null;
    var divs=doc.querySelectorAll('div');
    for(var i=0;i<divs.length;i++){
      var t=(divs[i].textContent||'').trim();
      if(/computer generated|dijana oleh komputer|computer-generated/i.test(t) && t.length<140){ note=divs[i]; break; }
    }
    if(note) note.parentNode.insertBefore(el, note);
    else {
      var foot=doc.querySelector('.pdoc-footer-note');
      if(foot) doc.insertBefore(el, foot);
      else doc.appendChild(el);
    }
  });
}
function tid(){
  try { if (typeof getTenantId === 'function') return getTenantId(); } catch(e) {}
  try { var id = window.APP && APP.tenant && APP.tenant.id; return id || null; } catch(e) { return null; }
}
var loadedFor='';
async function hydrate(){
  var id=tid();
  if(id && loadedFor===id){ paint(); return; }
  if(!id){ if(loadedFor){ cached=''; loadedFor=''; } paint(); return; }
  cached=fromApp();
  if(cached){ loadedFor=id; paint(); return; }
  if(!window.sb){ paint(); return; }
  try{
    var r=await sb.from('tenants').select('config').eq('id',id).maybeSingle();
    var cfg=(r.data&&r.data.config)||{};
    if(typeof cfg==='string'){ try{cfg=JSON.parse(cfg)}catch(e){cfg={}} }
    cached=String((cfg.company_profile&&cfg.company_profile.invoice_terms)||'').trim();
  }catch(e){}
  loadedFor=id;
  paint();
}
hydrate();
setInterval(function(){ hydrate(); paint(); }, 900);
new MutationObserver(function(){ paint(); }).observe(document.documentElement,{childList:true,subtree:true});
})();
