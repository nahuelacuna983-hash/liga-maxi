/* APdB Staging — authenticated HTTP cross-user Storage acceptance.
   Uses a *real Supabase Auth session*, never fabricated JWT claims.
   Run only with a synthetic non-Norte test account.
   Prints status codes and PASS/FAIL, never credentials, tokens or document bodies.
*/
const { strict: assert } = require('node:assert');
const BASE='https://wffvmthdmmjwspnozyrv.supabase.co';
const DOC='apdb-staging-sintetica/2027/femenino-staging/a7000000-0000-4000-8000-000000000011/a7000000-0000-4000-8000-000000000301/1797393030571-apdb-2027-prueba-sintetica.pdf';
const KEY=process.env.APDB_STAGING_PUBLISHABLE_KEY;
const EMAIL=process.env.APDB_STAGING_CROSS_USER_EMAIL;
const PASSWORD=process.env.APDB_STAGING_CROSS_USER_PASSWORD;

async function request(endpoint, opts={}) {
  const response = await fetch(BASE+endpoint,{...opts,signal:AbortSignal.timeout(20000)});
  return response;
}
async function main(){
  if(!KEY||!EMAIL||!PASSWORD){
    console.error('BLOCKED: protected Staging credentials not configured; no HTTP acceptance performed');
    process.exitCode=2;return;
  }
  const signIn=await request('/auth/v1/token?grant_type=password',{
    method:'POST',
    headers:{apikey:KEY,'Content-Type':'application/json'},
    body:JSON.stringify({email:EMAIL,password:PASSWORD})
  });
  if(signIn.status!==200){
    console.error('BLOCKED: Auth synthetic account sign-in failed HTTP '+signIn.status);
    process.exitCode=2;return;
  }
  const session=await signIn.json();
  const token=session.access_token;
  assert(token,'Missing Auth session');
  const authHeaders={apikey:KEY,Authorization:'Bearer '+token};
  const who=await request('/auth/v1/user',{headers:authHeaders});
  if(who.status!==200)throw Error('Auth JWT verification failed HTTP '+who.status);
  const profile=await who.json();
  if(profile.role!=='authenticated'||!profile.id)throw Error('Token not an authenticated Auth identity');
  const res=await request('/storage/v1/object/authenticated/documentos/'+DOC,{headers:authHeaders});
  const first=Buffer.from(await res.arrayBuffer()).subarray(0,5).toString('utf8');
  if(res.status===200||res.status===206||first==='%PDF-')throw Error('SECURITY FAILURE: foreign user received Norte PDF HTTP '+res.status);
  if(![400,401,403,404].includes(res.status))throw Error('INCONCLUSIVE: Storage HTTP '+res.status);
  console.log('PASS: Real Auth-signed token of synthetic foreign user cannot read Norte private PDF (HTTP '+res.status+').');
}
main().catch(e=>{console.error('FAIL: '+e.message);process.exitCode=1;});
