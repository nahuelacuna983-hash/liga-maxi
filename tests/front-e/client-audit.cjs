'use strict';
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs'),cp=require('node:child_process');
const original=cp.execFileSync('git',['show','88d61741b52e8ac93c3f4c47342a9661bb4c2b86:app_online.js'],{encoding:'utf8',maxBuffer:2e6});
const fixed=fs.readFileSync('app_online.js','utf8');
function section(src,name){const re=new RegExp('^(?:async )?function '+name+'\\(', 'm');const start=src.search(re);if(start<0)return '';const after=src.slice(start+1).search(/\n(?:async )?function /);return src.slice(start,after<0?src.length:start+1+after);}
const names=['claveSimulacionesPlanner','cargarTorneoActivo','capturarContextoPrivado','contextoPrivadoVigente','cargarDocumentosCategoria','cargarDocumentosJugadoresCategoria','cargarJugadoresDirectosCategoria','cargarJugadoresCategoria','cargarRequisitosDocumentales','cargarDocumentosDriveCategoria','cargarAuditoriaDocumentalCategoria','cargarAuditoriasIACategoria','limpiarEstadoPrivadoAuth'];
function context(source){
 const state={authUser:{id:'user-a'},sesionPrivadaVersion:0,categorias:[],documentosPorCategoriaId:{},documentosJugadoresPorCategoriaId:{},jugadoresPorCategoriaId:{}};
 const c=vm.createContext({console,estado:state,window:{APDB_STAGING:true},APP_CONFIG:{producto:{storageRoot:'app'},organizacionActiva:{id:'apdb',slug:'audit-a',storageSlug:'audit-a'}},TORNEO_ID:'t-initial',TORNEO_ID_FALLBACK:'historical',SUPABASE_URL:'https://synthetic.invalid',contarPartidosTorneo:async()=>1,aplicarConfiguracionVisual:()=>{},$:()=>null,
  aplicarBloqueoDelegado:()=>{},aplicarBloqueoAsociacion:()=>{},renderDocumentacionDelegado:()=>{},normalizarJugadoresDesdeDocumentos:rows=>rows,slugify:s=>s});
 for(const name of names){const body=section(source,name);if(body)vm.runInContext(body,c);}
 return c;
}
function queryClient(){
 const rows=[{id:'b-new',organizacion_id:'org-b',estado:'en_juego',nombre:'B',temporada:'2027'},{id:'a-old',organizacion_id:'org-a',estado:'en_juego',nombre:'A',temporada:'2027'}];
 return {from(table){let data=table==='organizaciones'?[{id:'org-a',slug:'audit-a'}]:rows.slice();const q={select(){return q},or(){return q},eq(k,v){data=data.filter(r=>r[k]===v);return q},in(k,v){data=data.filter(r=>v.includes(r[k]));return q},order(){return q},limit(n){data=data.slice(0,n);return q},maybeSingle(){return Promise.resolve({data:data[0]||null,error:null})},then(resolve){return Promise.resolve({data,error:null}).then(resolve)}};return q;}};
}
async function check(source){
 const c=context(source);c.supabaseClient=queryClient();await c.cargarTorneoActivo();const selected=c.TORNEO_ID;
 c.TORNEO_ID='t-a';const plannerA=c.claveSimulacionesPlanner();c.TORNEO_ID='t-b';const plannerB=c.claveSimulacionesPlanner();
 let release;c.supabaseClient={rpc(){return new Promise(resolve=>release=resolve)}};
 const pending=c.cargarDocumentosCategoria('category');c.limpiarEstadoPrivadoAuth();c.estado.authUser={id:'user-b'};
 release({data:[{id:'private-a',storage_path:'private-a.pdf'}],error:null});const returned=await pending;
 const staleLeaked=!!c.estado.documentosPorCategoriaId.category?.length||returned.length>0;
 return {selected,plannerCollision:plannerA===plannerB,staleLeaked};
}
(async()=>{
 const before=await check(original),after=await check(fixed);
 assert.deepEqual(before,{selected:'b-new',plannerCollision:true,staleLeaked:true});
 assert.deepEqual(after,{selected:'a-old',plannerCollision:false,staleLeaked:false});
 const c=context(fixed);c.supabaseClient=queryClient();c.window.APDB_TOURNAMENT_ID='b-new';await assert.rejects(()=>c.cargarTorneoActivo());assert.equal(c.TORNEO_ID,'');
 let release;c.TORNEO_ID='t-a';c.supabaseClient={from(){const q={select(){return q},or(){return q},eq(){return q},order(){return q},then(resolve){return new Promise(r=>release=r).then(resolve)}};return q;}};
 const pending=c.cargarRequisitosDocumentales();await Promise.resolve();await Promise.resolve();c.limpiarEstadoPrivadoAuth();c.estado.authUser=null;release({data:[{id:'old-requirement'}],error:null});assert.equal((await pending).length,0);assert.equal(c.estado.requisitosDocumentales.length,0);
 // Same browser storage namespace survives reload but differs by project/organization/tournament.
 c.TORNEO_ID='t-a';const k=c.claveSimulacionesPlanner();const reload=context(fixed);reload.TORNEO_ID='t-a';reload.estado.authUser=c.estado.authUser;reload.APP_CONFIG.organizacionActiva.id=c.APP_CONFIG.organizacionActiva.id;assert.equal(k,reload.claveSimulacionesPlanner());
 reload.SUPABASE_URL='https://other-project.invalid';assert.notEqual(k,reload.claveSimulacionesPlanner());
 let staleChecks=0;
 const readers=['cargarDocumentosCategoria','cargarDocumentosJugadoresCategoria','cargarJugadoresDirectosCategoria','cargarJugadoresCategoria','cargarRequisitosDocumentales','cargarDocumentosDriveCategoria','cargarAuditoriaDocumentalCategoria','cargarAuditoriasIACategoria'];
 for(const reader of readers)for(const transition of ['session','tournament','organizer']){
   const x=context(fixed);x.limpiarEstadoPrivadoAuth();let release;
   const wait=()=>new Promise(r=>release=r);
   const query=()=>{const q={select(){return q},or(){return q},eq(){return q},order(){return q},then(resolve){return wait().then(resolve)}};return q;};x.supabaseClient={rpc:query,from:query};
   const pending=x[reader]('cat-a',true);await Promise.resolve();await Promise.resolve();
   if(transition==='session'){x.limpiarEstadoPrivadoAuth();x.estado.authUser={id:'user-b'};}
   if(transition==='tournament')x.TORNEO_ID='t-other';
   if(transition==='organizer')x.APP_CONFIG.organizacionActiva.id='org-other';
   release({data:[{id:'old-private-row'}],error:null});assert.equal((await pending).length,0,reader+' '+transition);staleChecks++;
 }
 const live=context(fixed);live.supabaseClient={rpc:async(name,args)=>({data:[{id:args.p_categoria_id}],error:null})};
 assert.equal((await live.cargarDocumentosCategoria('cat-a'))[0].id,'cat-a');
 assert.equal((await live.cargarDocumentosCategoria('cat-b'))[0].id,'cat-b');
 assert.equal(live.estado.documentosPorCategoriaId['cat-a'][0].id,'cat-a');
 const req=context(fixed);req.TORNEO_ID='t-a';req.APP_CONFIG.organizacionActiva.id='org-a';
 req.supabaseClient={from(){let rows=[{id:'own-default',organizacion_id:'org-a',torneo_id:null,activo:true},{id:'own-current',organizacion_id:'org-a',torneo_id:'t-a',activo:true},{id:'other-tournament',organizacion_id:'org-a',torneo_id:'t-b',activo:true},{id:'other-org',organizacion_id:'org-b',torneo_id:null,activo:true}];
 const q={select(){return q},order(){return q},eq(k,v){rows=rows.filter(r=>r[k]===v);return q},or(expr){assert.equal(expr,'torneo_id.eq.t-a,torneo_id.is.null');rows=rows.filter(r=>r.torneo_id==='t-a'||r.torneo_id===null);return q},then(resolve){return Promise.resolve({data:rows,error:null}).then(resolve)}};return q;}};
 assert.deepEqual(Array.from(await req.cargarRequisitosDocumentales(),r=>r.id),['own-default','own-current']);
 const report={synthetic:true,organizationDefaultRequirementsPreserved:true,staleChecks,currentCategoryReads:2,before,after,foreignTournamentPinDenied:true,lateRequirementsDiscarded:true,reloadNamespaceStable:true,otherProjectSeparated:true};
 fs.mkdirSync('audit-output',{recursive:true});fs.writeFileSync('audit-output/front-e-client.json',JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
})().catch(e=>{console.error(e);process.exitCode=1;});
