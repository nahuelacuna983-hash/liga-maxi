"use strict";
// Exercises the REAL packaged index_online.html with JavaScript ON.
// Synthetic in-memory Supabase transport is used; no external requests, credentials,
// real sessions or hosted database connections are permitted.
const {test,expect}=require("@playwright/test");
const fs=require("node:fs"),os=require("node:os"),path=require("node:path"),http=require("node:http");
const {spawnSync}=require("node:child_process");
const base="/apdb-2027-prueba/";
const allowed=new Set(["index.html","index_online.html","app_online.js","apdb-administrative-adapter.js","manifest.json","sw.js","release-integrity.json","icon-192.png","icon-512.png"]);
const jsStub=`
(function(){
window.__GSession=JSON.parse(sessionStorage.getItem('g-session')||'null');window.__GRole=sessionStorage.getItem('g-role')||'asociacion';const empty=location.search.includes("empty");
const torneo={id:"test-tournament",organizacion_id:"org-a",nombre:"Torneo sintético",temporada:"2027",estado:empty?"borrador":"en_juego",tipo:"clausura"};
const categoria={id:"test-category",nombre:"Maxi +35 A",torneo_id:torneo.id,estado:"activo",formato:"liga",playoffs:4,clasificados:4,series_playoff:{}};
const partido={id:"test-match",categoria_id:categoria.id,jornada:1,local:"Equipo A",visitante:"Equipo B",puntos_local:65,puntos_visitante:59,estado_resultado:"jugado",categorias:{nombre:categoria.nombre,torneo_id:torneo.id},fecha:"2027-03-10"};
function query(table){
  const filter={};
  const obj={
    select(columns){if(['partidos','match_schedules','playoff_matches'].includes(table)&&(/cargado_por|informado_por|observacion/.test(columns)||columns==='*'))throw Error('Unsafe sports projection');return obj},or(){return obj},eq(k,v){filter[k]=v;return obj},in(k,v){filter[k]=v;return obj},order(){return obj},limit(){return obj},
    neq(){return obj},gte(){return obj},lte(){return obj},is(){return obj},not(){return obj},range(){return obj},
    maybeSingle(){return Promise.resolve({data:table==="torneos"?torneo:table==="organizaciones"?{id:"org-a"}:null,error:null,count:1})},
    single(){return Promise.resolve({data:null,error:null,count:0})},
    insert(){return Promise.resolve({data:null,error:null})},update(){return obj},upsert(){return obj},delete(){return obj},
    then(resolve,reject){
      let data=[];
      if(table==="torneos")data=[{...torneo,id:"foreign-tournament",organizacion_id:"org-b"},torneo];
      if(table==="categorias")data=[categoria];
      if(table==="partidos")data=[partido];
      if(table==="app_usage_events")data=[];
      if(empty&&!window.__GSession&&table!=="organizaciones")data=[];
      data=data.filter(row=>Object.entries(filter).every(([k,v])=>Array.isArray(v)?v.includes(k.split(".").reduce((r,p)=>r?.[p],row)):k.split(".").reduce((r,p)=>r?.[p],row)===v));
      return Promise.resolve({data,error:null,count:data.length}).then(resolve,reject);
    }
  };
  return obj;
}
window.supabase={
  createClient(){
    return {
      from:query,
      rpc(name,args){
        let data=[];
        if(name==='get_current_app_user_permissions')data=[{role:window.__GRole,active:true,can_view:true,can_manage_tournaments:window.__GRole==='asociacion',can_correct_results:window.__GRole==='asociacion',can_load_results:true,torneo_id:torneo.id,categoria_nombre:categoria.nombre,equipo_nombre:'Equipo A',display_name:'Synthetic'}];
        if(name==='apdb_list_sports_admin'&&args.p_kind==='partidos')data=[partido];
        const q={order(){return q},then(resolve,reject){return Promise.resolve({data,error:null}).then(resolve,reject)}};return q;
      },
      auth:{
        getSession(){return Promise.resolve({data:{session:window.__GSession},error:null})},
        onAuthStateChange(){return {data:{subscription:{unsubscribe(){}}}}},
        signInWithPassword(){const user={id:'synthetic-'+window.__GRole};window.__GSession={user};sessionStorage.setItem('g-session',JSON.stringify(window.__GSession));sessionStorage.setItem('g-role',window.__GRole);return Promise.resolve({data:{user,session:window.__GSession},error:null})},
        signOut(){window.__GSession=null;sessionStorage.removeItem('g-session');sessionStorage.removeItem('g-role');return Promise.resolve({error:null})}
      },
      storage:{from(){return {list:async()=>({data:[],error:null}),download:async()=>({data:null,error:null}),upload:async()=>({data:null,error:null})}}}
    };
  }
};
})();`;
function build(){
 const root=fs.mkdtempSync(path.join(os.tmpdir(),"apdb-js-on-")),config=path.join(root,"config.json"),site=path.join(root,"site");
 fs.writeFileSync(config,JSON.stringify({environment:"staging",supabaseUrl:"https://wffvmthdmmjwspnozyrv.supabase.co",supabaseAnonKey:"sb_publishable_test_only_0123456789",publicBasePath:base,resetDatabaseOnStart:false}));
 const r=spawnSync(process.execPath,["tools/build-apdb-staging.cjs",config,site],{encoding:"utf8"});
 if(r.status!==0)throw Error("Synthetic package build failed: "+r.stderr);
 const app=fs.readFileSync(path.join(site,'app_online.js'),'utf8');
 if(app.includes('eshbydpsmypflfxpmhyk')||app.includes('7d0971e3-66ee-4791-bcbf-bace1d2fefb9'))throw Error('Production fallback in build');
 const files=fs.readdirSync(site).sort();expect(files).toEqual([...allowed].sort());
 const assets=[...new Set([...app.matchAll(/assets\/escudos\/[^"']+/g)].map(m=>m[0]))];
 const missing=assets.filter(f=>!fs.existsSync(f));expect(missing).toEqual([]);
 fs.mkdirSync('audit-output',{recursive:true});
 fs.writeFileSync('audit-output/front-g-package.json',JSON.stringify({synthetic:true,files,productionFallbacksAbsent:true,referencedShields:assets.length,missingRepositoryShields:missing,shieldsIncludedInNineFiles:false,externalDependencies:['jsdelivr Supabase SDK major 2','api.qrserver.com'],serviceWorkerFetchCache:false},null,2));
 return {root,site};
}
async function serve(site){
 const server=http.createServer((req,res)=>{
   let url;try{url=new URL(req.url,"http://localhost")}catch{return res.writeHead(400).end()}
   if(!url.pathname.startsWith(base))return res.writeHead(404).end();
   const relative=url.pathname.slice(base.length)||"index.html";
   if(!allowed.has(relative))return res.writeHead(404).end();
   const target=path.join(site,relative);
   if(!fs.existsSync(target))return res.writeHead(404).end();
   const mime=relative.endsWith(".js")?"text/javascript":relative.endsWith(".json")?"application/json":relative.endsWith(".png")?"image/png":"text/html";
   res.writeHead(200,{"content-type":mime,"cache-control":"no-store"});fs.createReadStream(target).pipe(res);
 });
 await new Promise(ok=>server.listen(0,"127.0.0.1",ok));
 return {server,url:"http://127.0.0.1:"+server.address().port+base};
}
for(const v of [{name:'desktop',width:1440,height:900},{name:'mobile',width:390,height:844}])for(const empty of [false,true]){
 test('G roles and visibility '+v.name+' empty='+empty,async({browser})=>{
  const pkg=build(),host=await serve(pkg.site),context=await browser.newContext({viewport:{width:v.width,height:v.height},serviceWorkers:'block'}),page=await context.newPage();const errors=[],external=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',route=>{const u=route.request().url();if(u.startsWith(host.url))return route.continue();if(u.startsWith('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2'))return route.fulfill({contentType:'text/javascript',body:jsStub});external.push(u);return route.abort();});
  try{
   await page.goto(host.url+(empty?'?empty=1':''));
   if(empty)await expect(page.locator('#publico-fixture')).toContainText('No hay torneos publicados');
   else await expect(page.locator('#publico-fixture')).toContainText('Equipo A');
   await page.locator('#tab-acceso').click();
   await page.locator('#auth-email').fill('synthetic@example.invalid');await page.locator('#auth-password').fill('synthetic-not-a-real-password');
   await page.locator('#auth-login').click();
   await expect.poll(()=>page.evaluate(()=>estado.asociacionDesbloqueada)).toBe(true);
   expect(await page.evaluate(()=>TORNEO_ID)).toBe('test-tournament');
   await page.evaluate(()=>localStorage.setItem(claveSimulacionesPlanner(),JSON.stringify({synthetic:{name:'private-plan'}})));
   await page.reload();await expect.poll(()=>page.evaluate(()=>typeof estado!=='undefined'&&estado.asociacionDesbloqueada)).toBe(true);
   expect(await page.evaluate(()=>JSON.parse(localStorage.getItem(claveSimulacionesPlanner())).synthetic.name)).toBe('private-plan');
   await page.locator('#tab-asociacion').click();await expect(page.locator('#vista-asociacion')).toHaveClass(/activa/);
   await page.evaluate(()=>{window.__GRole='delegado';window.__OldRpc=supabaseClient.rpc;supabaseClient.rpc=(name,args)=>name==='apdb_list_team_documents'&&args.p_categoria_id==='late-private'?new Promise(r=>window.__ReleaseOld=r):window.__OldRpc(name,args);window.__OldRequest=cargarDocumentosCategoria('late-private',true);});
   await page.locator('#tab-acceso').click();await page.locator('#auth-email').fill('delegate@example.invalid');await page.locator('#auth-password').fill('synthetic-not-a-real-password');await page.locator('#auth-login').click();
   await expect.poll(()=>page.evaluate(()=>estado.delegadoDesbloqueado)).toBe(true);
   const late=await page.evaluate(async()=>{window.__ReleaseOld({data:[{id:'old-session-document'}],error:null});const rows=await window.__OldRequest;supabaseClient.rpc=window.__OldRpc;return {rows:rows.length,cached:!!estado.documentosPorCategoriaId['late-private']?.length};});
   expect(late).toEqual({rows:0,cached:false});
   expect(await page.evaluate(()=>Object.keys(JSON.parse(localStorage.getItem(claveSimulacionesPlanner())||'{}')).length)).toBe(0);
   await page.locator('#tab-delegados').click();await expect(page.locator('#vista-delegados')).toHaveClass(/activa/);
   expect(await page.evaluate(()=>Object.keys(localStorage).some(k=>k.includes('_partidos_')))).toBe(false);
   await page.locator('#tab-acceso').click();
   await Promise.all([page.waitForEvent('domcontentloaded'),page.locator('#auth-logout').click()]);
   await page.waitForFunction(()=>typeof estado!=='undefined'&&estado.authUser===null);
   if(empty)await expect(page.locator('#publico-fixture')).toContainText('No hay torneos publicados');
   expect(errors).toEqual([]);expect(external.filter(u=>!u.includes('api.qrserver.com'))).toEqual([]);
   fs.mkdirSync('audit-output',{recursive:true});await page.screenshot({path:'audit-output/front-g-'+v.name+'-'+empty+'.png',fullPage:true});
   fs.writeFileSync('audit-output/front-g-'+v.name+'-'+empty+'.json',JSON.stringify({synthetic:true,roles:['publico','asociacion','delegado'],empty,late,errors,external,realBackend:false},null,2));
  }finally{await context.close();await new Promise(r=>host.server.close(r));fs.rmSync(pkg.root,{recursive:true,force:true});}
 });
}
