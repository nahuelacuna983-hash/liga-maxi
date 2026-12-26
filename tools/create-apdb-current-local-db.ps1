# APdB 2027 - Create a SECOND disposable database only on the known local PG17 cluster.
# Explicit opt-in invocation. Never touches the previously restored historical database.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
$createdb = 'C:\Program Files\PostgreSQL\17\bin\createdb.exe'
foreach ($exe in @($psql,$createdb)) {
  if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing PostgreSQL 17 tool: $exe" }
}
$target = 'apdb_2027_current_restore_test'
$oldPass = $env:PGPASSWORD
$oldSsl = $env:PGSSLMODE
$oldTimeout = $env:PGCONNECT_TIMEOUT
$secure = $null
$ptr = [IntPtr]::Zero
try {
  $secure = Read-Host 'Password LOCAL postgres for second disposable test database (NOT Supabase)' -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  $ptr = [IntPtr]::Zero
  $secure.Dispose()
  $secure = $null
  $env:PGSSLMODE = 'disable'
  $env:PGCONNECT_TIMEOUT = '5'
  $args = @('--no-psqlrc','--no-password','--set=ON_ERROR_STOP=1','--tuples-only','--no-align',
    '--host=127.0.0.1','--port=5433','--username=postgres','--dbname=postgres')
  $identity = @(& $psql @args "--command=SELECT current_database() || '|' || inet_server_port() || '|' || current_setting('server_version')" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($identity -join '').Trim() -notmatch '^postgres\|5433\|17\.') {
    throw ('REFUSED: local postgres server identity failed: ' + ($identity -join ' '))
  }
  $others = @(& $psql @args "--command=SELECT count(*) FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres','apdb_2027_restore_test')" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($others -join '').Trim() -ne '0') {
    throw ('REFUSED: current test DB or another unexpected database already exists: ' + ($others -join ' '))
  }
  $historical = @(& $psql @args "--command=SELECT count(*) FROM pg_database WHERE datname='apdb_2027_restore_test'" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($historical -join '').Trim() -ne '1') {
    throw 'REFUSED: historic local restore test not found; wrong local cluster'
  }
  & $createdb '--host=127.0.0.1' '--port=5433' '--username=postgres' '--owner=postgres' '--template=template0' '--encoding=UTF8' $target
  if ($LASTEXITCODE -ne 0) { throw 'Creating secondary local disposable database failed' }
  Write-Output "SECOND_DISPOSABLE_DATABASE_CREATED: $target (127.0.0.1:5433)"
  Write-Output 'Historical test database remains untouched'
} finally {
  if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
  if ($secure) { $secure.Dispose() }
  $env:PGPASSWORD = $oldPass
  $env:PGSSLMODE = $oldSsl
  $env:PGCONNECT_TIMEOUT = $oldTimeout
}
