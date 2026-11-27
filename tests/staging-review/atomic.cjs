'use strict';
const fs=require('fs'),path=require('path'),Module=require('module');
const h=fs.readFileSync(path.join(__dirname,'../front-e/pg-audit.cjs'),'utf8');const begin=h.indexOf(' const baseline='),end=h.indexOf('})().catch(');
const runner=new Module(__filename,module);runner.filename=__filename;runner.paths=module.paths;
runner._compile(h.slice(0,begin)+fs.readFileSync(path.join(__dirname,'checks.inc'),'utf8')+'\n'+h.slice(end).replace('console.error(e.message)','console.error(e.stack)'),__filename);
