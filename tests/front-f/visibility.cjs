'use strict';
const fs=require('node:fs'),path=require('node:path'),Module=require('node:module');
const harness=fs.readFileSync(path.join(__dirname,'../front-e/pg-audit.cjs'),'utf8');
const start=harness.indexOf(' const baseline='),end=harness.indexOf('})().catch(');
if(start<0||end<0)throw Error('Review bootstrap layout');
const runner=new Module(__filename,module);runner.filename=__filename;runner.paths=module.paths;
runner._compile(harness.slice(0,start)+fs.readFileSync(path.join(__dirname,'visibility.inc'),'utf8')+'\n'+harness.slice(end),__filename);
