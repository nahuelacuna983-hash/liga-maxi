// node tests/security/apdb_result_history.cjs (PostgreSQL 17 bin on PATH or PG_BIN)
const fs = require('node:fs'), path = require('node:path'), os = require('node:os');
const {execFileSync} = require('node:child_process');
const assert = require('node:assert/strict'), vm = require('node:vm');
const {randomUUID} = require('node:crypto');
const read = f => fs.readFileSync(f,'utf8');
const migration = read('supabase/migrations/20261216000000_apdb_result_history_scope.sql');
const schema = read('supabase/migrations/20261111000000_apdb_isolated_schema.sql');
const tables = ['app_users','app_user_permissions','torneos','categorias','partidos','result_change_logs'];
const ddl = tables.map(name => {
  const start = schema.indexOf('create table public."'+name+'" (');
  assert.ok(start >= 0);
  return schema.slice(start,schema.indexOf(');',start)+2);
}).join('\n');
const view = schema.slice(schema.indexOf('create or replace view public."v_result_change_logs_admin"'),schema.indexOf('revoke all on public."v_result_change_logs_admin"'));
async function web(){
  const js = read('app_online.js');
  const code = js.slice(js.indexOf('async function cargarCambiosResultados()'),js.indexOf('function resultadoAuditadoLabel'));
  const estado = {eventosUso:['intacto']};
  let response = {data:[{accion:'corregir'}]};
  const run = vm.runInNewContext(code+'\ncargarCambiosResultados',{estado,supabaseClient:{
    rpc(name,args){assert.equal(name,'apdb_list_result_change_logs_admin');assert.equal(JSON.stringify(args),'{"p_limit":120}');return response;}
  }});
  assert.equal(await run(),response.data);
  response = {error:{message:'denegado'}};
  assert.equal((await run()).length,0);
  assert.equal(estado.cambiosResultadosError,'denegado');
  assert.deepEqual(estado.eventosUso,['intacto']);
  console.log('PASS JS RPC, 120, success, error clears history, usage unchanged');
}
function database(){
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(),'apdb-history-'));
  const data = path.join(tmp,'db'), pw = path.join(tmp,'pw');
  const password = randomUUID(), port = String(49000+Math.floor(Math.random()*12000));
  const env = { ...process.env, PGPASSWORD:password, PGCLIENTENCODING:'UTF8' };
  for(const key of ['PGSERVICE','PGSERVICEFILE','PGOPTIONS','PGHOSTADDR']) delete env[key];
  const run = (exe,args,input) => execFileSync(path.join(process.env.PG_BIN || '',exe),args,
    {env,input,encoding:'utf8',stdio:exe==='pg_ctl'?'ignore':['pipe','pipe','inherit']});
  let started = false;
  try {
    fs.writeFileSync(pw,password+'\n',{mode:0o600});
    run('initdb',['-D',data,'-U','postgres','-A','scram-sha-256','--pwfile',pw,'--no-locale','-E','UTF8']);
    fs.unlinkSync(pw);
    run('pg_ctl',['-D',data,'-l',path.join(tmp,'pg.log'),'-o','-h 127.0.0.1 -p '+port,'-w','start']);
    started = true;
    const query = sql => run('psql',['-X','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-U','postgres','-p',port,'-d','postgres'],sql).trim();
    console.log(query("select version();"));
    query(read('tests/security/apdb_result_history.sql').replace('-- SCHEMA',()=>ddl+'\n'+view)
      .replace('-- MIGRATION',()=>migration+'\n'+migration));
    console.log('PASS PostgreSQL: migration twice, ACL, Association, scope, Delegate, revoked, anonymous, order and limit');
  } finally {
    if(started) run('pg_ctl',['-D',data,'-m','fast','-w','stop']);
    fs.rmSync(tmp,{recursive:true,force:true});
  }
}
web().then(database).catch(e=>{console.error(e.message);process.exitCode=1;});
