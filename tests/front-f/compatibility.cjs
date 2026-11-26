'use strict';
// Reuse ONLY the disposable local PG bootstrap and synthetic fixture from E.
// No E assertions are rerun; no remote connection or credentials are accepted.
const fs=require('node:fs'),path=require('node:path'),Module=require('node:module');
const harness=fs.readFileSync(path.join(__dirname,'../front-e/pg-audit.cjs'),'utf8');
const start=harness.indexOf(' const baseline=');
const end=harness.indexOf('})().catch(');
if(start<0||end<0)throw Error('E harness layout changed; review reuse');
const checks=fs.readFileSync(path.join(__dirname,'checks.inc'),'utf8');
const runner=new Module(__filename,module);runner.filename=__filename;runner.paths=module.paths;
runner._compile(harness.slice(0,start)+checks+'\n'+harness.slice(end),__filename);
