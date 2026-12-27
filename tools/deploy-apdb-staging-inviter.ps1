param(
  [string]$ProjectRef = "wffvmthdmmjwspnozyrv"
)

$ErrorActionPreference = "Stop"
$expected = "wffvmthdmmjwspnozyrv"
if ($ProjectRef -ne $expected) {
  throw "Refusado: este script solo puede apuntar al proyecto APdB Staging autorizado."
}
if (-not (Get-Command supabase -ErrorAction SilentlyContinue)) {
  throw "Falta Supabase CLI; no se modifico ningun proyecto."
}
if ([string]::IsNullOrWhiteSpace($env:SUPABASE_ACCESS_TOKEN)) {
  throw "Defina SUPABASE_ACCESS_TOKEN en la sesion local; no lo incluya en argumentos ni archivos."
}

supabase functions deploy invitar-delegado --project-ref $expected
if ($LASTEXITCODE -ne 0) {
  throw "El despliegue de la Edge Function fallo con codigo $LASTEXITCODE."
}
Write-Output "APDB_STAGING_INVITE_FUNCTION_DEPLOYED"
