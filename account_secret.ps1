# ============================================================
#  Test-UiPathAuth.ps1
#  Diagnóstico de autenticación y acceso a UiPath Cloud Orchestrator
#  Auth: Username + Password + Client ID/Secret (OAuth2)
#
#  Flow A — Client Credentials only:
#  .\Test-UiPathAuth.ps1 -ClientId "xxx" -ClientSecret "yyy" -Account "acct" -Tenant "tenant"
#
#  Flow B — ROPC (+ Username & Password):
#  .\Test-UiPathAuth.ps1 -ClientId "xxx" -ClientSecret "yyy" -Account "acct" -Tenant "tenant" `
#                        -Username "user@company.com" -Password "pass"
#
#  With package download:
#  .\Test-UiPathAuth.ps1 ... -PackageId "MyPackage" -PackageVersion "1.0.0"
# ============================================================

param(
    [Parameter(Mandatory = $true)]
    [string]$ClientId,

    [Parameter(Mandatory = $true)]
    [string]$ClientSecret,

    [Parameter(Mandatory = $true)]
    [string]$Account,

    [Parameter(Mandatory = $true)]
    [string]$Tenant,

    # Optional: triggers ROPC flow (username + password grant)
    [Parameter(Mandatory = $false)]
    [string]$Username = "",

    [Parameter(Mandatory = $false)]
    [string]$Password = "",

    [Parameter(Mandatory = $false)]
    [string]$PackageId = "",

    [Parameter(Mandatory = $false)]
    [string]$PackageVersion = "",

    [Parameter(Mandatory = $false)]
    [string]$FolderId = ""
)

# ── Helpers ──────────────────────────────────────────────────
function Write-Step { param([string]$msg) Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Write-OK   { param([string]$msg) Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Write-FAIL { param([string]$msg) Write-Host "  [FAIL] $msg" -ForegroundColor Red }
function Write-INFO { param([string]$msg) Write-Host "  [INFO] $msg" -ForegroundColor Yellow }

function Get-HttpStatus {
    param([string]$Uri, [hashtable]$Headers)
    try {
        $r = Invoke-WebRequest -Uri $Uri -Headers $Headers -Method GET -UseBasicParsing
        return $r.StatusCode
    } catch {
        return $_.Exception.Response.StatusCode.value__
    }
}

$ErrorActionPreference = "Stop"
$BaseOrchestratorUrl   = "https://cloud.uipath.com/$Account/$Tenant/orchestrator_"
$script:AccessToken    = $null

# ─────────────────────────────────────────────────────────────
# PASO 1 — Obtener Access Token
#   Flow A: client_credentials  → Client ID + Secret only
#   Flow B: password grant      → Client ID + Secret + Username + Password
# ─────────────────────────────────────────────────────────────
Write-Step "1/5 — Obteniendo Access Token"

try {
    if ($Username -and $Password) {
        Write-INFO "Flujo: Resource Owner Password Credentials (ROPC)"
        Write-INFO "       Client ID + Secret + Username + Password"

        $body = @{
            grant_type    = "password"
            client_id     = $ClientId
            client_secret = $ClientSecret
            username      = $Username
            password      = $Password
            scope         = "OR.Packages OR.Packages.Read OR.Execution.Read"
        } | ConvertTo-Json

    } else {
        Write-INFO "Flujo: Client Credentials"
        Write-INFO "       Client ID + Secret only"

        $body = @{
            grant_type    = "client_credentials"
            client_id     = $ClientId
            client_secret = $ClientSecret
            scope         = "OR.Packages OR.Packages.Read OR.Execution.Read"
        } | ConvertTo-Json
    }

    $tokenResponse = Invoke-RestMethod `
        -Uri         "https://account.uipath.com/oauth/token" `
        -Method      POST `
        -Body        $body `
        -ContentType "application/json"

    $script:AccessToken = $tokenResponse.access_token

    if (-not $script:AccessToken) { throw "access_token vacío en la respuesta." }

    $preview = $script:AccessToken.Substring(0, [Math]::Min(40, $script:AccessToken.Length))
    Write-OK "Token obtenido : $preview..."
    Write-INFO "Expires in     : $($tokenResponse.expires_in) segundos"
    Write-INFO "Token type     : $($tokenResponse.token_type)"
}
catch {
    Write-FAIL "No se pudo obtener el Access Token."
    Write-FAIL $_.Exception.Message
    Write-Host ""
    Write-INFO "Posibles causas:"
    Write-INFO "  - Client ID o Client Secret incorrectos"
    Write-INFO "  - La app externa no está registrada en UiPath Cloud"
    Write-INFO "  - Username/Password incorrectos (flow B)"
    Write-INFO "  - Scopes no habilitados para esta app en el portal"
    exit 1
}

# Headers base reutilizables
$headers = @{
    "Authorization" = "Bearer $script:AccessToken"
    "Content-Type"  = "application/json"
}

if ($FolderId) {
    $headers["X-UIPATH-OrganizationUnitId"] = $FolderId
    Write-INFO "Modern Folder ID agregado: $FolderId"
}

# ─────────────────────────────────────────────────────────────
# PASO 2 — Validar acceso al tenant / Orchestrator
# ─────────────────────────────────────────────────────────────
Write-Step "2/5 — Verificando acceso al Orchestrator ($Account / $Tenant)"

$statusCode = Get-HttpStatus -Uri "$BaseOrchestratorUrl/odata/Packages" -Headers $headers

switch ($statusCode) {
    200     { Write-OK "HTTP 200 — Acceso al tenant confirmado." }
    401     { Write-FAIL "HTTP 401 — Token inválido o expirado."; exit 1 }
    403     { Write-FAIL "HTTP 403 — Sin permisos en este tenant. Verifica scopes de la app."; exit 1 }
    404     { Write-FAIL "HTTP 404 — Account o Tenant name incorrecto."; Write-INFO "URL usada: $BaseOrchestratorUrl"; exit 1 }
    default { Write-FAIL "HTTP $statusCode — Error inesperado."; exit 1 }
}

# ─────────────────────────────────────────────────────────────
# PASO 3 — Listar paquetes
# ─────────────────────────────────────────────────────────────
Write-Step "3/5 — Listando paquetes disponibles"

try {
    $packagesResponse = Invoke-RestMethod `
        -Uri     "$BaseOrchestratorUrl/odata/Packages" `
        -Headers $headers `
        -Method  GET

    $packages = $packagesResponse.value

    if ($packages.Count -eq 0) {
        Write-INFO "No se encontraron paquetes."
        Write-INFO "Tip: Si usas Modern Folders agrega -FolderId <id>"
        Write-INFO "Tip: Verifica que la app tenga scope OR.Packages.Read"
    } else {
        Write-OK "$($packages.Count) paquete(s) encontrado(s):"
        $packages | ForEach-Object {
            Write-Host "      $($_.Id)  v$($_.Version)" -ForegroundColor White
        }
    }
}
catch {
    Write-FAIL "Error listando paquetes: $($_.Exception.Message)"
}

# ─────────────────────────────────────────────────────────────
# PASO 4 — Listar procesos
# ─────────────────────────────────────────────────────────────
Write-Step "4/5 — Listando procesos (Processes)"

try {
    $processesResponse = Invoke-RestMethod `
        -Uri     "$BaseOrchestratorUrl/odata/Processes" `
        -Headers $headers `
        -Method  GET

    $processes = $processesResponse.value

    if ($processes.Count -eq 0) {
        Write-INFO "No se encontraron procesos en este tenant/folder."
    } else {
        Write-OK "$($processes.Count) proceso(s) encontrado(s):"
        $processes | ForEach-Object {
            Write-Host "      $($_.Name)  [$($_.EnvironmentName)]" -ForegroundColor White
        }
    }
}
catch {
    Write-FAIL "Error listando procesos: $($_.Exception.Message)"
}

# ─────────────────────────────────────────────────────────────
# PASO 5 — Descarga de paquete específico (opcional)
# ─────────────────────────────────────────────────────────────
Write-Step "5/5 — Descarga de paquete específico"

if (-not $PackageId -or -not $PackageVersion) {
    Write-INFO "Skipped — usa -PackageId y -PackageVersion para probar la descarga."
    Write-INFO "Ejemplo: .\Test-UiPathAuth.ps1 ... -PackageId 'MiPaquete' -PackageVersion '1.0.0'"
} else {
    try {
        $downloadUrl = "$BaseOrchestratorUrl/odata/Packages/UiPath.Server.Configuration.OData.DownloadPackage(key='$PackageId',version='$PackageVersion')"
        $outputFile  = "$PackageId.$PackageVersion.nupkg"

        Write-INFO "Descargando: $downloadUrl"

        Invoke-WebRequest `
            -Uri             $downloadUrl `
            -Headers         $headers `
            -Method          GET `
            -OutFile         $outputFile `
            -UseBasicParsing

        $fileSize = (Get-Item $outputFile).Length / 1KB
        Write-OK "Descargado: $outputFile ($([Math]::Round($fileSize, 2)) KB)"
    }
    catch {
        $statusCode = $_.Exception.Response.StatusCode.value__
        Write-FAIL "Error al descargar. HTTP $statusCode"
        switch ($statusCode) {
            403 { Write-INFO "Sin permiso para descargar. Verifica scope OR.Packages en la app." }
            404 { Write-INFO "Paquete/versión no encontrado. Verifica Id y Version exactos." }
            default { Write-FAIL $_.Exception.Message }
        }
    }
}

# ─────────────────────────────────────────────────────────────
# Resumen
# ─────────────────────────────────────────────────────────────
Write-Host "`n============================================" -ForegroundColor Cyan
Write-Host "  Diagnóstico completado." -ForegroundColor Cyan
Write-Host "  Orchestrator : $BaseOrchestratorUrl" -ForegroundColor Cyan
Write-Host "  Account      : $Account" -ForegroundColor Cyan
Write-Host "  Tenant       : $Tenant" -ForegroundColor Cyan
Write-Host "============================================`n" -ForegroundColor Cyan
