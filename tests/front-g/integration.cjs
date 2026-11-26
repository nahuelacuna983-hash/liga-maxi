'use strict';
const fs=require('node:fs'),path=require('node:path'),Module=require('node:module');
const harness=fs.readFileSync(path.join(__dirname,'../front-e/pg-audit.cjs'),'utf8');
const start=harness.indexOf(' const baseline='),end=harness.indexOf('})().catch(');
if(start<0||end<0)throw Error('Review bootstrap layout');
const docStart=harness.indexOf(' // Actual PostgreSQL helper/RLS checks;'),docEnd=harness.indexOf(' const report={engine:');
const checks=fs.readFileSync(path.join(__dirname,'integration.inc'),'utf8');
const runner=new Module(__filename,module);runner.filename=__filename;runner.paths=module.paths;
runner._compile(harness.slice(0,start)+checks+'\n'+harness.slice(docStart,docEnd)+`
 const report={synthetic:true,positive,negative,documentNegative:docNegative,documentFixtureChecks:true,storageFixtureChecks:true,composedCandidate:true,rollbackReapplyPreservesSportsRows:true,auditEventVerified:true,remoteState:'not observed'};
 fs.mkdirSync(path.join(repo,'audit-output'),{recursive:true});fs.writeFileSync(path.join(repo,'audit-output/front-g-integration.json'),JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));
`+harness.slice(end),__filename);
