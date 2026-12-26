"use strict";
const assert=require("node:assert/strict");
const {validate,requiredCIV2,requiredRealV2}=require("../tools/apdb-delivery-readiness.cjs");
const baseline="a3e7f17b8c7a3c97f46d050cc88199c786f47d9c";
const run="https://github.com/nahuelacuna983-hash/liga-maxi/actions/runs/50695509965";
const base=()=>({
 format:"apdb-2027-prehandoff-evidence-v2",
 candidate_sha:baseline,
 ci:Object.fromEntries(requiredCIV2.map(k=>[k,{status:"pass",commit_sha:baseline,url:run}])),
 real:Object.fromEntries(requiredRealV2.map(k=>[k,{status:"pending"}]))
});
const evidence=base();
for(const key of ["real_database_restore","private_storage_bytes_backup","private_storage_local_replay"])
 evidence.real[key]={status:"pass",evidence_reference:"PR46 evidence verified 2026-12-20"};
const report=validate(evidence);
assert.equal(report.planning,"GO");
assert.equal(report.publication,"NO-GO");
assert.deepEqual(report.missingForPlanning,[]);
assert.equal(report.missingForPublication.length,6);
assert.deepEqual(Object.keys(report.ci),requiredCIV2);
assert.deepEqual(Object.keys(report.real),requiredRealV2);
assert.equal(report.real.private_storage_local_replay,"pass");
assert.equal(report.real.hosted_jwt_negative_tests,"pending");
for(const key of requiredCIV2){
 const bad=base();bad.ci[key].commit_sha="0".repeat(40);
 assert.throws(()=>validate(bad),/CI SHA mismatch/);
}
const unsubstantiated=base();
unsubstantiated.real.isolated_storage_real_replay={status:"pass"};
assert.throws(()=>validate(unsubstantiated),/PASS without an audit reference/);
const blocked=base();blocked.ci.evaluation_auth_storage_isolated.status="fail";
assert.equal(validate(blocked).planning,"NO-GO");
const hypothetical=base();
for(const key of requiredRealV2)
 hypothetical.real[key]={status:"pass",evidence_reference:"Synthetic operator attestation only"};
assert.equal(validate(hypothetical).publication,"GO-REQUIRES_SEPARATE_OPERATOR_ACTION");
console.log("APDB_PREHANDOFF_V2_RELEASE_GATE_OK CI=3 VERIFIED_LOCAL=3 REMAINING_REAL=6 PUBLICATION=NO_GO");
