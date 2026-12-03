// Run: npm i jsdom (outside repo) && node tools/tests/role-config-guard.test.js
const {JSDOM}=require('jsdom');const fs=require('fs');
const src=fs.readFileSync(require('path').join(__dirname,'../../app/role-config-guard.js'),'utf8');
let pass=0,fail=0;function ok(c,m){c?pass++:fail++;console.log((c?'PASS ':'FAIL ')+m)}
function mk(){
  const dom=new JSDOM('<div id="rp-save-msg"></div>',{runScripts:'outside-only'});const w=dom.window;
  const DB={A:{roles:{staff:['x']}},B:{roles:{admin:['a'],manager:['m'],'operator + helper':['hr_attendance','sales'],'live host':['pos']}}};
  w.__fail=false;w.__saved=null;
  w.sb={from:()=>({select:()=>({eq:(c,id)=>({maybeSingle:async()=>w.__fail?{error:{message:'boom'}}:{data:{config:DB[id]}}})})})};
  w.APP={language:'en',tenant:{id:'A',config:DB.A},tenantConfig:{roles:{staff:['x']}}};
  w.buildSidebar=()=>{};
  w._rolePermsState={};
  w._rpRemoveRole=function(r){delete w._rolePermsState[r]};
  w._rpSave=async function(){w.__saved=JSON.parse(JSON.stringify(w._rolePermsState))};
  w.eval(src);return w;
}
(async()=>{
  // 1 reload on tenant switch
  let w=mk();w._rcg.watch();w.APP.tenant.id='B';w._rcg.watch();await new Promise(r=>setTimeout(r,50));
  ok(Object.keys(w.APP.tenantConfig.roles).includes('operator + helper'),'support switch reloads client roles into APP.tenantConfig');
  ok(w.APP.tenant.config.roles['live host'],'APP.tenant.config reloaded');
  // 2 save with stale state keeps server custom roles
  w=mk();w.APP.tenant.id='B';w._rolePermsState={staff:['s'],cashier:[],accountant:['acc'],manager:['m'],admin:['a']};w._rcg.wrap();
  await w._rpSave();
  ok(w.__saved && w.__saved['operator + helper'] && w.__saved['live host'],'stale editor save preserves custom roles from server');
  ok(w.__saved.accountant[0]==='acc','edited role value kept');
  // 3 intentional removal honoured
  w=mk();w.APP.tenant.id='B';w._rolePermsState={'live host':['pos'],staff:[]};w._rcg.wrap();w._rpRemoveRole('live host');
  await w._rpSave();ok(w.__saved && !w.__saved['live host'] && w.__saved['operator + helper'],'role removed in session stays removed, others preserved');
  // 4 server read failure aborts
  w=mk();w.APP.tenant.id='B';w.__fail=true;w._rcg.wrap();await w._rpSave();
  ok(w.__saved===null && /cancelled/.test(w.document.getElementById('rp-save-msg').textContent),'read failure aborts save (no blind overwrite)');
  console.log(pass+' pass '+fail+' fail');process.exit(fail?1:0);
})();
