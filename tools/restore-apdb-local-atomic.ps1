# APdB 2027 - Atomic restore ATTEMPT in existing empty disposable local PG17 database.
# Never remote, never production. On error --single-transaction rolls back DB writes.
[CmdletBinding()]
param(
  [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup'),
  [ValidatePattern('^apdb-staging-\d{8}-\d{6}
)
$ErrorActionPreference = 'Stop'
$target = $TargetDatabase
$hostName = '127.0.0.1'
$port = '5433'
$pgBin = 'C:\Program Files\PostgreSQL\17\bin'
$psql = Join-Path $pgBin 'psql.exe'
$restore = Join-Path $pgBin 'pg_restore.exe'
foreach ($exe in @($psql,$restore)) {
  if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing executable: $exe" }
}
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) { throw 'Backup directory missing' }
$dump = Join-Path $BackupDirectory ($ArchiveBaseName + '.dump')
$manifest = Join-Path $BackupDirectory ($ArchiveBaseName + '.manifest.txt')
foreach ($file in @($dump,$manifest)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required known archive missing: $file" }
}
$manifestText = Get-Content -LiteralPath $manifest -Raw
$actualHash = (Get-FileHash -LiteralPath $dump -Algorithm SHA256).Hash
if ($manifestText -notmatch 'SHA256:\s*([A-Fa-f0-9]{64})' -or $Matches[1] -ne $actualHash) { throw 'REFUSED: dump SHA256 does not match manifest' }
if ($manifestText -notmatch 'Bytes:\s*(\d+)' -or [int64]$Matches[1] -ne (Get-Item -LiteralPath $dump).Length) { throw 'REFUSED: dump size does not match manifest' }
if ($manifestText -notmatch 'Project:\s*APdB 2027 Staging ONLY' -or
    $manifestText -notmatch 'Host:\s*db\.wffvmthdmmjwspnozyrv\.supabase\.co') {
  throw 'REFUSED: wrong backup project'
}
$oldPass = $env:PGPASSWORD
$oldHost = $env:PGHOST
$oldPort = $env:PGPORT
$oldDb = $env:PGDATABASE
$oldSsl = $env:PGSSLMODE
$oldTimeout = $env:PGCONNECT_TIMEOUT
$secure = $null
$ptr = [IntPtr]::Zero
try {
  $secure = Read-Host 'Password LOCAL PostgreSQL 17 user postgres (NOT Supabase)' -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  $ptr = [IntPtr]::Zero
  $secure.Dispose()
  $secure = $null
  $env:PGHOST = $hostName
  $env:PGPORT = $port
  $env:PGDATABASE = $target
  $env:PGSSLMODE = 'disable'
  $env:PGCONNECT_TIMEOUT = '5'
  $args = @("--host=$hostName","--port=$port","--username=postgres","--dbname=$target",
    '--no-password','--no-psqlrc','--tuples-only','--no-align','--set=ON_ERROR_STOP=1')
  $identity = @(& $psql @args '--command=SELECT current_database() || ''|'' || inet_server_port() || ''|'' || current_setting(''server_version'')' 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($identity -join '').Trim() -notmatch ('^' + [regex]::Escape($target) + '\\|5433\\|17\\.')) {
    throw ('REFUSED: local database identity not confirmed: ' + ($identity -join ' '))
  }
  $tableCount = @(& $psql @args "--command=SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema')" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($tableCount -join '').Trim() -ne '0') {
    throw ('REFUSED: existing database is not empty. Will not alter it: ' + ($tableCount -join ' '))
  }
  if ($EnableLocalRoleBootstrap) {
    # Roles are CLUSTER-GLOBAL, not scoped to the disposable test database.
    # Reject unexpected databases to avoid changing a shared PostgreSQL cluster.
    $otherDatabases = @(& $psql @args "--command=SELECT count(*) FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres','apdb_2027_restore_test','apdb_2027_current_restore_test')" 2>&1)
    if ($LASTEXITCODE -ne 0 -or ($otherDatabases -join '').Trim() -ne '0') {
      throw ('REFUSED: unexpected other databases in local cluster: ' + ($otherDatabases -join ' '))
    }
    $roles = @('anon','authenticated','service_role','authenticator',
      'supabase_auth_admin','supabase_storage_admin','supabase_admin',
      'dashboard_user','supabase_read_only_user')
    $roleSql = New-Object System.Collections.Generic.List[string]
    $roleSql.Add('BEGIN;')
    foreach ($role in $roles) {
      # Fixed identifiers only; NOLOGIN, no privileges, no membership, no RLS bypass.
      $roleSql.Add(('DO $apdb$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''{0}'') THEN CREATE ROLE {0} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS; END IF; END $apdb$;' -f $role))
    }
    $roleSql.Add('COMMIT;')
    $roleScript = Join-Path $BackupDirectory ('apdb-local-roles-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.sql')
    if (Test-Path -LiteralPath $roleScript) { throw 'REFUSED: role script already exists' }
    [IO.File]::WriteAllLines($roleScript,[string[]]$roleSql,(New-Object Text.UTF8Encoding($false)))
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: creating only missing NOLOGIN / NOBYPASSRLS skeleton roles in isolated 5433 cluster'
    $roleOut = @(& $psql @args "--file=$roleScript" 2>&1)
    if ($LASTEXITCODE -ne 0) {
      throw ('REFUSED: local role bootstrap failed: ' + ($roleOut -join ' '))
    }
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: complete; roles are placeholders, NOT Supabase production roles'
  } else {
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: disabled (use explicit -EnableLocalRoleBootstrap to create missing local NOLOGIN roles)'
  }
  $log = Join-Path $BackupDirectory ('apdb-atomic-restore-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.log')
  if (Test-Path -LiteralPath $log) { throw 'REFUSED: log already exists' }
  # PostgreSQL template0 already creates public; skip only CREATE SCHEMA public.
  # Keep all public tables, data, policies, grants and other catalog entries.
  $catalog = @(& $restore --list $dump)
  if ($LASTEXITCODE -ne 0) { throw 'REFUSED: pg_restore catalog unavailable' }
  $publicSchemaEntries = @($catalog | Where-Object {
    $_ -match '^\s*\d+;\s+\d+\s+\d+\s+SCHEMA\s+-\s+public(?:\s|$)'
  })
  if ($publicSchemaEntries.Count -ne 1) {
    throw ("REFUSED: expected exactly one public SCHEMA creation entry; found " + $publicSchemaEntries.Count)
  }
  $filteredCatalog = @($catalog | Where-Object {
    $_ -notmatch '^\s*\d+;\s+\d+\s+\d+\s+SCHEMA\s+-\s+public(?:\s|$)'
  })
  $catalogList = Join-Path $BackupDirectory ('apdb-atomic-restore-list-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.txt')
  if (Test-Path -LiteralPath $catalogList) { throw 'REFUSED: restore catalog path exists' }
  [IO.File]::WriteAllLines($catalogList,[string[]]$filteredCatalog,(New-Object Text.UTF8Encoding($false)))
  Write-Output 'EXCLUDED_SCHEMA_CREATION: public only; all data entries retained'
  # For pg_restore, single-transaction implies exit-on-error and rolls back on any error.
  # No owner/ACL restoration from this archive; managed Supabase roles and Storage bytes remain separate.
  $restoreArgs = @("--host=$hostName","--port=$port","--username=postgres","--dbname=$target",
    '--no-owner','--no-acl','--single-transaction','--exit-on-error',"--use-list=$catalogList","$dump")
  Write-Output "LOCAL_ATOMIC_RESTORE_ATTEMPT: $target (127.0.0.1:5433)"
  $previousPreference = $ErrorActionPreference
  try {
    # PowerShell 5.1 can wrap native stderr in nonterminating ErrorRecords.
    $ErrorActionPreference = 'Continue'
    $raw = @(& $restore @restoreArgs 2>&1)
    $restoreCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
  }
  $lines = @('APDB_2027_LOCAL_ATOMIC_RESTORE_ATTEMPT',
    "Database: $target", 'Host: 127.0.0.1', 'Port: 5433',
    "Archive: $([IO.Path]::GetFileName($dump))",
    "pg_restore_exit_code: $restoreCode", "Catalog_list: $([IO.Path]::GetFileName($catalogList))",
    'One public SCHEMA creation skipped; no other archive item skipped.',
    'No owner/ACL restoration. Storage bytes not included.',
    'Output:') + @($raw | ForEach-Object { $_.ToString() })
  [IO.File]::WriteAllLines($log,[string[]]$lines,(New-Object Text.UTF8Encoding($false)))
  Write-Output "RESTORE_EXIT_CODE: $restoreCode"
  Write-Output "RESTORE_LOG: $log"
  if ($restoreCode -ne 0) {
    Write-Output 'NO_GO: atomic restore failed; transaction should be rolled back; check log for root cause'
    exit 2
  }
  Write-Output 'RESTORE_SQL_APPLIED: yes; Auth/ACL and private Storage still NOT certified'
} finally {
  if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
  if ($secure) { $secure.Dispose() }
  $env:PGPASSWORD = $oldPass
  $env:PGHOST = $oldHost
  $env:PGPORT = $oldPort
  $env:PGDATABASE = $oldDb
  $env:PGSSLMODE = $oldSsl
  $env:PGCONNECT_TIMEOUT = $oldTimeout
}
)][string]$ArchiveBaseName = 'apdb-staging-20261212-200352',
  [ValidateSet('apdb_2027_restore_test','apdb_2027_current_restore_test')]
  [string]$TargetDatabase = 'apdb_2027_restore_test',
  [switch]$EnableLocalRoleBootstrap
)
$ErrorActionPreference = 'Stop'
$target = 'apdb_2027_restore_test'
$hostName = '127.0.0.1'
$port = '5433'
$pgBin = 'C:\Program Files\PostgreSQL\17\bin'
$psql = Join-Path $pgBin 'psql.exe'
$restore = Join-Path $pgBin 'pg_restore.exe'
foreach ($exe in @($psql,$restore)) {
  if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing executable: $exe" }
}
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) { throw 'Backup directory missing' }
$dump = Join-Path $BackupDirectory 'apdb-staging-20261212-200352.dump'
$manifest = Join-Path $BackupDirectory 'apdb-staging-20261212-200352.manifest.txt'
foreach ($file in @($dump,$manifest)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required known archive missing: $file" }
}
$manifestText = Get-Content -LiteralPath $manifest -Raw
$actualHash = (Get-FileHash -LiteralPath $dump -Algorithm SHA256).Hash
if ($manifestText -notmatch 'SHA256:\s*([A-Fa-f0-9]{64})' -or $Matches[1] -ne $actualHash) { throw 'REFUSED: dump SHA256 does not match manifest' }
if ($manifestText -notmatch 'Bytes:\s*(\d+)' -or [int64]$Matches[1] -ne (Get-Item -LiteralPath $dump).Length) { throw 'REFUSED: dump size does not match manifest' }
if ($manifestText -notmatch 'Project:\s*APdB 2027 Staging ONLY' -or
    $manifestText -notmatch 'Host:\s*db\.wffvmthdmmjwspnozyrv\.supabase\.co') {
  throw 'REFUSED: wrong backup project'
}
$oldPass = $env:PGPASSWORD
$oldHost = $env:PGHOST
$oldPort = $env:PGPORT
$oldDb = $env:PGDATABASE
$oldSsl = $env:PGSSLMODE
$oldTimeout = $env:PGCONNECT_TIMEOUT
$secure = $null
$ptr = [IntPtr]::Zero
try {
  $secure = Read-Host 'Password LOCAL PostgreSQL 17 user postgres (NOT Supabase)' -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  $ptr = [IntPtr]::Zero
  $secure.Dispose()
  $secure = $null
  $env:PGHOST = $hostName
  $env:PGPORT = $port
  $env:PGDATABASE = $target
  $env:PGSSLMODE = 'disable'
  $env:PGCONNECT_TIMEOUT = '5'
  $args = @("--host=$hostName","--port=$port","--username=postgres","--dbname=$target",
    '--no-password','--no-psqlrc','--tuples-only','--no-align','--set=ON_ERROR_STOP=1')
  $identity = @(& $psql @args '--command=SELECT current_database() || ''|'' || inet_server_port() || ''|'' || current_setting(''server_version'')' 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($identity -join '').Trim() -notmatch '^apdb_2027_restore_test\|5433\|17\.') {
    throw ('REFUSED: local database identity not confirmed: ' + ($identity -join ' '))
  }
  $tableCount = @(& $psql @args "--command=SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema')" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($tableCount -join '').Trim() -ne '0') {
    throw ('REFUSED: existing database is not empty. Will not alter it: ' + ($tableCount -join ' '))
  }
  if ($EnableLocalRoleBootstrap) {
    # Roles are CLUSTER-GLOBAL, not scoped to the disposable test database.
    # Reject unexpected databases to avoid changing a shared PostgreSQL cluster.
    $otherDatabases = @(& $psql @args "--command=SELECT count(*) FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres','apdb_2027_restore_test')" 2>&1)
    if ($LASTEXITCODE -ne 0 -or ($otherDatabases -join '').Trim() -ne '0') {
      throw ('REFUSED: unexpected other databases in local cluster: ' + ($otherDatabases -join ' '))
    }
    $roles = @('anon','authenticated','service_role','authenticator',
      'supabase_auth_admin','supabase_storage_admin','supabase_admin',
      'dashboard_user','supabase_read_only_user')
    $roleSql = New-Object System.Collections.Generic.List[string]
    $roleSql.Add('BEGIN;')
    foreach ($role in $roles) {
      # Fixed identifiers only; NOLOGIN, no privileges, no membership, no RLS bypass.
      $roleSql.Add(('DO $apdb$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''{0}'') THEN CREATE ROLE {0} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS; END IF; END $apdb$;' -f $role))
    }
    $roleSql.Add('COMMIT;')
    $roleScript = Join-Path $BackupDirectory ('apdb-local-roles-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.sql')
    if (Test-Path -LiteralPath $roleScript) { throw 'REFUSED: role script already exists' }
    [IO.File]::WriteAllLines($roleScript,[string[]]$roleSql,(New-Object Text.UTF8Encoding($false)))
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: creating only missing NOLOGIN / NOBYPASSRLS skeleton roles in isolated 5433 cluster'
    $roleOut = @(& $psql @args "--file=$roleScript" 2>&1)
    if ($LASTEXITCODE -ne 0) {
      throw ('REFUSED: local role bootstrap failed: ' + ($roleOut -join ' '))
    }
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: complete; roles are placeholders, NOT Supabase production roles'
  } else {
    Write-Output 'LOCAL_ROLE_BOOTSTRAP: disabled (use explicit -EnableLocalRoleBootstrap to create missing local NOLOGIN roles)'
  }
  $log = Join-Path $BackupDirectory ('apdb-atomic-restore-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.log')
  if (Test-Path -LiteralPath $log) { throw 'REFUSED: log already exists' }
  # PostgreSQL template0 already creates public; skip only CREATE SCHEMA public.
  # Keep all public tables, data, policies, grants and other catalog entries.
  $catalog = @(& $restore --list $dump)
  if ($LASTEXITCODE -ne 0) { throw 'REFUSED: pg_restore catalog unavailable' }
  $publicSchemaEntries = @($catalog | Where-Object {
    $_ -match '^\s*\d+;\s+\d+\s+\d+\s+SCHEMA\s+-\s+public(?:\s|$)'
  })
  if ($publicSchemaEntries.Count -ne 1) {
    throw ("REFUSED: expected exactly one public SCHEMA creation entry; found " + $publicSchemaEntries.Count)
  }
  $filteredCatalog = @($catalog | Where-Object {
    $_ -notmatch '^\s*\d+;\s+\d+\s+\d+\s+SCHEMA\s+-\s+public(?:\s|$)'
  })
  $catalogList = Join-Path $BackupDirectory ('apdb-atomic-restore-list-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.txt')
  if (Test-Path -LiteralPath $catalogList) { throw 'REFUSED: restore catalog path exists' }
  [IO.File]::WriteAllLines($catalogList,[string[]]$filteredCatalog,(New-Object Text.UTF8Encoding($false)))
  Write-Output 'EXCLUDED_SCHEMA_CREATION: public only; all data entries retained'
  # For pg_restore, single-transaction implies exit-on-error and rolls back on any error.
  # No owner/ACL restoration from this archive; managed Supabase roles and Storage bytes remain separate.
  $restoreArgs = @("--host=$hostName","--port=$port","--username=postgres","--dbname=$target",
    '--no-owner','--no-acl','--single-transaction','--exit-on-error',"--use-list=$catalogList","$dump")
  Write-Output "LOCAL_ATOMIC_RESTORE_ATTEMPT: $target (127.0.0.1:5433)"
  $previousPreference = $ErrorActionPreference
  try {
    # PowerShell 5.1 can wrap native stderr in nonterminating ErrorRecords.
    $ErrorActionPreference = 'Continue'
    $raw = @(& $restore @restoreArgs 2>&1)
    $restoreCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
  }
  $lines = @('APDB_2027_LOCAL_ATOMIC_RESTORE_ATTEMPT',
    'Database: apdb_2027_restore_test', 'Host: 127.0.0.1', 'Port: 5433',
    "Archive: $([IO.Path]::GetFileName($dump))",
    "pg_restore_exit_code: $restoreCode", "Catalog_list: $([IO.Path]::GetFileName($catalogList))",
    'One public SCHEMA creation skipped; no other archive item skipped.',
    'No owner/ACL restoration. Storage bytes not included.',
    'Output:') + @($raw | ForEach-Object { $_.ToString() })
  [IO.File]::WriteAllLines($log,[string[]]$lines,(New-Object Text.UTF8Encoding($false)))
  Write-Output "RESTORE_EXIT_CODE: $restoreCode"
  Write-Output "RESTORE_LOG: $log"
  if ($restoreCode -ne 0) {
    Write-Output 'NO_GO: atomic restore failed; transaction should be rolled back; check log for root cause'
    exit 2
  }
  Write-Output 'RESTORE_SQL_APPLIED: yes; Auth/ACL and private Storage still NOT certified'
} finally {
  if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
  if ($secure) { $secure.Dispose() }
  $env:PGPASSWORD = $oldPass
  $env:PGHOST = $oldHost
  $env:PGPORT = $oldPort
  $env:PGDATABASE = $oldDb
  $env:PGSSLMODE = $oldSsl
  $env:PGCONNECT_TIMEOUT = $oldTimeout
}
