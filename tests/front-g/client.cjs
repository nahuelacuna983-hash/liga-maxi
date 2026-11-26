'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');const source=fs.readFileSync('app_online.js','utf8');
function section(name){const start=source.search(new RegExp('^(?:async )?function '+name+'\\(','m'));assert.ok(start>=0);const next=source.slice(start+1).search(/\n(?:async )?function /);return source.slice(start,next<0?source.length:start+1+next);}
(async()=>{
 let stale=0;
 for(const name of ['cargarCategorias','cargarPartidosCategoria','cargarResultadosPlayoffCategoria','cargarProgramacionCategoria'])for(const transition of ['session','tournament','organizer']){
  let release;const q={select(){return q},eq(){return q},order(){return q},then(resolve){return new Promise(r=>release=r).then(resolve)}};
  const c=vm.createContext({window:{APDB_STAGING:true},estado:{authUser:{id:'a'},sesionPrivadaVersion:0,playoffsPorCategoria:{},programacionPorCategoriaId:{}},TORNEO_ID:'t-a',APP_CONFIG:{organizacionActiva:{id:'org-a'}},supabaseClient:{from:()=>q},obtenerCategoriaPorNombre:()=>({id:'cat-a'})});
  for(const fn of ['capturarContextoPrivado','contextoPrivadoVigente',name])vm.runInContext(section(fn),c);
  const pending=c[name]('cat-a',true);await Promise.resolve();await Promise.resolve();
  if(transition==='session'){c.estado.sesionPrivadaVersion++;c.estado.authUser={id:'b'};}if(transition==='tournament')c.TORNEO_ID='t-b';if(transition==='organizer')c.APP_CONFIG.organizacionActiva.id='org-b';
  release({data:[{id:'private-old'}],error:null});assert.equal((await pending).length,0);stale++;
 }
 const calls=[],statuses=[];let home='Own';
 const row={querySelector:s=>({value:s.includes('puntos-local')?'80':s.includes('puntos-visitante')?'70':s.includes('visitante')?'Other':home})};
 const button={dataset:{fase:'final',llave:'1',partidoNumero:'1'},closest:()=>row};
 const c=vm.createContext({console,estado:{asociacionDesbloqueada:true,usuarioAsociacion:{},playoffsPorCategoria:{Category:[{id:'match',fase:'final',llave:'1',partido_numero:1,local:'Own',visitante:'Other'}]}},$:id=>({value:id==='asociacion-categoria'?'Category':''}),obtenerCategoriaPorNombre:()=>({id:'cat'}),modoDefinicionRonda:()=>'',usaRpcResultadosSeguros:()=>true,setStatus:(...args)=>statuses.push(args),supabaseClient:{rpc:async(name,args)=>{calls.push({name,args});return {error:null}}},cargarResultadosPlayoffCategoria:async()=>{},renderPlayoffsAsociacion:()=>{},renderCierreAsociacion:()=>{},registrarUso:()=>{}});
 vm.runInContext(section('guardarResultadoPlayoffAsociacion'),c);
 await c.guardarResultadoPlayoffAsociacion({target:{closest:()=>button}});assert.equal(calls.length,1);assert.equal(calls[0].name,'apdb_set_playoff_result');assert.deepEqual(Object.keys(calls[0].args).sort(),['p_away_score','p_home_score','p_match_id']);
 home='Other team';await c.guardarResultadoPlayoffAsociacion({target:{closest:()=>button}});assert.equal(calls.length,1);
 c.estado.playoffsPorCategoria.Category=[];home='Own';await c.guardarResultadoPlayoffAsociacion({target:{closest:()=>button}});assert.equal(calls.length,1);
 const storage=new Map();const planner=vm.createContext({console,window:{APDB_STAGING:true},estado:{authUser:{id:'a'},asociacionDesbloqueada:true},TORNEO_ID:'t',SUPABASE_URL:'https://synthetic.invalid',APP_CONFIG:{producto:{storageRoot:'test'},organizacionActiva:{id:'org'}},localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)}});
 for(const name of ['claveSimulacionesPlanner','leerSimulacionesPlannerGuardadas','escribirSimulacionesPlannerGuardadas'])vm.runInContext(section(name),planner);
 planner.escribirSimulacionesPlannerGuardadas({plan:'private'});assert.equal(planner.leerSimulacionesPlannerGuardadas().plan,'private');
 planner.estado.authUser={id:'b'};assert.equal(Object.keys(planner.leerSimulacionesPlannerGuardadas()).length,0);
 planner.estado.authUser=null;assert.throws(()=>planner.escribirSimulacionesPlannerGuardadas({}));assert.equal(Object.keys(planner.leerSimulacionesPlannerGuardadas()).length,0);
 const report={synthetic:true,plannerIdentityIsolation:true,staleSportsResponses:stale,resultRpcOnly:true,structureMutationRejected:true,unpersistedPlayoffRejected:true};fs.mkdirSync('audit-output',{recursive:true});fs.writeFileSync('audit-output/front-g-client.json',JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
})().catch(e=>{console.error(e);process.exitCode=1});
