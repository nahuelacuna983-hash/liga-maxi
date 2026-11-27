-- Operator template only. Run after an authorized read-only comparison and a verified backup.
-- Use the SAME database session for these settings and the reviewed migration file.
-- Replace both values with the captured catalog fingerprint and backup receipt SHA256.
select set_config('apdb.approved_fingerprint','<64-hex-catalog-fingerprint>',false);
select set_config('apdb.backup_receipt_sha256','<64-hex-verified-backup-receipt>',false);
-- Inspect both returned settings, then manually execute the single reviewed migration.
-- Never save real credentials or receipt material into this repository.
