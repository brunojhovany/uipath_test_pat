# ============================================================
#  Test-UiPathAuth.ps1
#  Diagnóstico de autenticación y acceso a UiPath Cloud Orchestrator
#  Uso: .\Test-UiPathAuth.ps1 -PAT "tu-PAT" -Account "tu-account" -Tenant "tu-tenant"
# ============================================================

param(
    [Parameter(Mandatory = $true)]
    [string]$PAT,

    [Parameter(Mandatory = $true)]
    [string]$Account,

    [Parameter(Mandatory = $true)]
    [string]$Tenant,

    [Parameter(Mandatory = $false)]
    [string]$PackageId = "",

    [Parameter(Mandatory = $false)]
    [string]$PackageVersion = "",

    [Parameter(Mandatory = $false)]
    [string]$FolderId = ""
)

# ── Helpers ──────────────────────────────────────────────────
function Write-Step { param([string]$msg) Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Write-OK   { param([string]$msg) Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-FAIL { param([string]$msg) Write-Host "  [FAIL] $msg" -ForegroundColor Red }
function Write-INFO { param([string]$msg) Write-Host "  [INFO] $msg" -ForegroundColor Yellow }

$ErrorActionPreference = "Stop"
$BaseOrchestratorUrl   = "https://cloud.uipath.com/$Account/$Tenant/orchestrator_"
$script:AccessToken    = $null

# ─────────────────────────────────────────────────────────────
# PASO 1 — Obtener Access Token con el PAT
# ─────────────────────────────────────────────────────────────
Write-Step "1/5 — Obteniendo Access Token (OAuth2 con PAT)"

try {
    $body = @{
        grant_type    = "refresh_token"
        client_id     = "5v7PmPJL6FOGu6RB8I1Y4adLBhIwovQN"   # Client ID público de UiPath Cloud
        refresh_token = $PAT
    } | ConvertTo-Json

    $tokenResponse = Invoke-RestMethod `
        -Uri    "https://account.uipath.com/oauth/token" `
        -Method POST `
        -Body   $body `
        -ContentType "application/json"

    $script:AccessToken = $tokenResponse.access_token

    if (-not $script:AccessToken) { throw "access_token vacío en la respuesta." }

    $preview = $script:AccessToken.Substring(0, [Math]::Min(30, $script:AccessToken.Length))
    Write-OK "Token obtenido: $preview..."
    Write-INFO "Expires in: $($tokenResponse.expires_in) segundos"
}
catch {
    Write-FAIL "No se pudo obtener el Access Token."
    Write-FAIL $_.Exception.Message
    exit 1
}

# Headers base reutilizables
$headers = @{
    Authorization  = "Bearer $script:AccessToken"
    "Content-Type" = "application/json"
}

# Header opcional de folder (Modern Folders)
if ($FolderId) {
    $headers["X-UIPATH-OrganizationUnitId"] = $FolderId
    Write-INFO "Folder ID agregado a los headers: $FolderId"
}

# ─────────────────────────────────────────────────────────────
# PASO 2 — Validar acceso al tenant / Orchestrator
# ─────────────────────────────────────────────────────────────
Write-Step "2/5 — Verificando acceso al Orchestrator ($Account / $Tenant)"

try {
    $statusResponse = Invoke-WebRequest `
        -Uri     "$BaseOrchestratorUrl/odata/Packages" `
        -Headers $headers `
        -Method  GET `
        -UseBasicParsing

    $statusCode = $statusResponse.StatusCode
    Write-OK "HTTP $statusCode — Acceso al tenant confirmado."
}
catch {
    $statusCode = $_.Exception.Response.StatusCode.value__
    Write-FAIL "HTTP $statusCode — Sin acceso al Orchestrator."

    switch ($statusCode) {
        401 { Write-INFO "401 → PAT inválido o expirado." }
        403 { Write-INFO "403 → PAT válido pero sin permisos en este tenant/folder." }
        404 { Write-INFO "404 → Account o Tenant name incorrecto en la URL." }
        default { Write-INFO "Error: $($_.Exception.Message)" }
    }
    exit 1
}

# ─────────────────────────────────────────────────────────────
# PASO 3 — Listar paquetes disponibles
# ─────────────────────────────────────────────────────────────
Write-Step "3/5 — Listando paquetes disponibles en el tenant"

try {
    $packagesResponse = Invoke-RestMethod `
        -Uri     "$BaseOrchestratorUrl/odata/Packages" `
        -Headers $headers `
        -Method  GET

    $packages = $packagesResponse.value

    if ($packages.Count -eq 0) {
        Write-INFO "No se encontraron paquetes. Verifica el folder o los permisos del PAT (scope: OR.Packages.Read)."
    }
    else {
        Write-OK "$($packages.Count) paquete(s) encontrado(s):"
        $packages | ForEach-Object {
            Write-Host "    - $($_.Id)  v$($_.Version)" -ForegroundColor White
        }
    }
}
catch {
    Write-FAIL "Error listando paquetes: $($_.Exception.Message)"
}

# ─────────────────────────────────────────────────────────────
# PASO 4 — Listar procesos (Processes)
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
    }
    else {
        Write-OK "$($processes.Count) proceso(s) encontrado(s):"
        $processes | ForEach-Object {
            Write-Host "    - $($_.Name)  [$($_.EnvironmentName)]" -ForegroundColor White
        }
    }
}
catch {
    Write-FAIL "Error listando procesos: $($_.Exception.Message)"
}

# ─────────────────────────────────────────────────────────────
# PASO 5 — Descargar paquete específico (opcional)
# ─────────────────────────────────────────────────────────────
Write-Step "5/5 — Descarga de paquete específico"

if (-not $PackageId -or -not $PackageVersion) {
    Write-INFO "Skipped — usa -PackageId y -PackageVersion para probar la descarga."
    Write-INFO "Ejemplo: .\Test-UiPathAuth.ps1 -PAT '...' -Account '...' -Tenant '...' -PackageId 'MiPaquete' -PackageVersion '1.0.0'"
}
else {
    try {
        $downloadUrl = "$BaseOrchestratorUrl/odata/Packages/UiPath.Server.Configuration.OData.DownloadPackage(key='$PackageId',version='$PackageVersion')"
        $outputFile  = "$PackageId.$PackageVersion.nupkg"

        Write-INFO "Descargando desde: $downloadUrl"

        Invoke-WebRequest `
            -Uri     $downloadUrl `
            -Headers $headers `
            -Method  GET `
            -OutFile $outputFile `
            -UseBasicParsing

        $fileSize = (Get-Item $outputFile).Length / 1KB
        Write-OK "Paquete descargado: $outputFile ($([Math]::Round($fileSize, 2)) KB)"
    }
    catch {
        $statusCode = $_.Exception.Response.StatusCode.value__
        Write-FAIL "Error al descargar el paquete. HTTP $statusCode"
        Write-FAIL $_.Exception.Message

        switch ($statusCode) {
            403 { Write-INFO "403 → Sin permiso para descargar. Verifica scope OR.Packages en el PAT." }
            404 { Write-INFO "404 → Paquete o versión no encontrada. Verifica el Id y Version exactos." }
        }
    }
}

# ─────────────────────────────────────────────────────────────
# Resumen final
# ─────────────────────────────────────────────────────────────
Write-Host "`n============================================" -ForegroundColor Cyan
Write-Host "  Diagnóstico completado." -ForegroundColor Cyan
Write-Host "  Orchestrator: $BaseOrchestratorUrl" -ForegroundColor Cyan
Write-Host "============================================`n" -ForegroundColor Cyan
