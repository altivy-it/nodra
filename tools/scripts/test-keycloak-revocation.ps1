<#
.SYNOPSIS
Valida que revogar vault:read no Keycloak nega o vault pelo BFF.

.DESCRIPTION
Substitui temporariamente as policies da permission vault-{VaultId}-vault-read
do client altivy-api por uma policy de tempo que sempre nega, executa pelo
gateway nginx o cenário E2E de negação (403 problem+json) e, no bloco finally,
restaura a policy do proprietário vault-{VaultId}-owner-{Username} e remove a
policy temporária. Depois da restauração, confirma que o vault volta a abrir.

O secret do provisionador vem de ALTIVY_PROVISIONER_CLIENT_SECRET no processo
ou dos arquivos -EnvironmentFile; as credenciais E2E vêm de
ALTIVY_E2E_USERNAME e ALTIVY_E2E_PASSWORD. Nenhum valor é impresso, e somente
as credenciais E2E são encaminhadas ao container Playwright.

.PARAMETER KeycloakBaseUrl
URL pública do Keycloak. Padrão: https://localhost:7443.

.PARAMETER AppBaseUrl
URL do Nodra pela borda nginx. Padrão: https://localhost:7443/nodra.

.PARAMETER Realm
Realm dedicado. Padrão: altivy.

.PARAMETER Username
Proprietário do vault provisionado. Padrão: lzocateli.

.PARAMETER VaultId
Vault sintético autorizado antes da revogação. Padrão: lab-0001.

.PARAMETER EnvironmentFile
Arquivos dotenv, separados por vírgula, lidos somente para variáveis ausentes no processo. Padrão no
Windows: %APPDATA%\Microsoft\UserSecrets\Altivy.Notes\.env.

.PARAMETER ContainerEngine
Motor de containers do runner Playwright: docker ou podman. Padrão: docker.

.PARAMETER PlaywrightImage
Imagem do runner E2E. Padrão: docker.io/lzocateli/playwright-e2e:0.1.0.

.PARAMETER VerifyOnly
Informa se a permission vault:read está apenas com a policy do proprietário,
sem alterar o Keycloak.

.PARAMETER RestoreOnly
Restaura a policy do proprietário e remove a policy temporária, sem E2E.

.EXAMPLE
pwsh -NoProfile -File tools/scripts/test-keycloak-revocation.ps1 --help

.EXAMPLE
pwsh -NoProfile -File tools/scripts/test-keycloak-revocation.ps1 `
  -ContainerEngine podman `
  -EnvironmentFile ~/.local/share/nodra-lab/secrets/nodra.env, ~/.local/share/nodra-lab/secrets/lab-user.env

.NOTES
Requer PowerShell 7.4+, Docker ou Podman, Keycloak e o Nodra saudáveis pela
borda nginx. Use somente vaults e usuários sintéticos de laboratório: durante o
ensaio, todos os usuários perdem vault:read no vault informado.

.LINK
../../docs/runbooks/rotacao-segredos-chaves-revogacao.md
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [ValidatePattern('^https?://')]
    [string] $KeycloakBaseUrl = 'https://localhost:7443',

    [ValidatePattern('^https?://')]
    [string] $AppBaseUrl = 'https://localhost:7443/nodra',

    [ValidatePattern('^[a-z0-9-]+$')]
    [string] $Realm = 'altivy',

    [ValidatePattern('^[a-z0-9._-]+$')]
    [string] $Username = 'lzocateli',

    [ValidatePattern('^[a-z0-9-]{1,64}$')]
    [string] $VaultId = 'lab-0001',

    [string[]] $EnvironmentFile,

    [ValidateSet('docker', 'podman')]
    [string] $ContainerEngine = 'docker',

    [string] $PlaywrightImage = 'docker.io/lzocateli/playwright-e2e:0.1.0',

    [switch] $VerifyOnly,

    [switch] $RestoreOnly,

    [Parameter(ValueFromRemainingArguments)]
    [string[]] $RemainingArguments
)

if ($RemainingArguments -contains '--help') {
    Get-Help $PSCommandPath -Full
    exit 0
}

if ($RemainingArguments.Count -gt 0) {
    [Console]::Error.WriteLine("Argumento desconhecido: $($RemainingArguments -join ' '). Use --help.")
    exit 2
}

$ErrorActionPreference = 'Stop'
$KeycloakBaseUrl = $KeycloakBaseUrl.TrimEnd('/')
$AppBaseUrl = $AppBaseUrl.TrimEnd('/')
$useNoProxy = ([Uri]$KeycloakBaseUrl).IsLoopback
$repository = Split-Path (Split-Path $PSScriptRoot)

if (-not $EnvironmentFile -and -not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
    $EnvironmentFile = @(Join-Path $env:APPDATA 'Microsoft/UserSecrets/Altivy.Notes/.env')
}

# pwsh -File entrega a lista como texto único; aceita vírgula como separador.
foreach ($path in @($EnvironmentFile | ForEach-Object { $_ -split ',' } | Where-Object { $_ })) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Arquivo de ambiente ausente: $path. Use --help." }
    foreach ($line in Get-Content -LiteralPath $path) {
        if ($line -match '^\s*(?:export\s+)?(?<name>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?<value>.*)\s*$' -and
            -not [Environment]::GetEnvironmentVariable($Matches.name, 'Process')) {
            [Environment]::SetEnvironmentVariable($Matches.name, $Matches.value.Trim().Trim('"').Trim("'"), 'Process')
        }
    }
}

if ([string]::IsNullOrWhiteSpace($env:ALTIVY_PROVISIONER_CLIENT_SECRET)) {
    throw 'Defina ALTIVY_PROVISIONER_CLIENT_SECRET no processo ou em -EnvironmentFile. Use --help.'
}

$resourceName = "vault-$VaultId"
$permissionName = "$resourceName-vault-read"
$ownerPolicyName = "$resourceName-owner-$Username"
$revokedPolicyName = "$resourceName-revocation-test"

function Get-AdminHeader {
    $token = Invoke-RestMethod -NoProxy:$useNoProxy -Method Post `
        -Uri "$KeycloakBaseUrl/realms/$Realm/protocol/openid-connect/token" `
        -ContentType 'application/x-www-form-urlencoded' `
        -Body @{ grant_type = 'client_credentials'; client_id = 'altivy-provisioner'; client_secret = $env:ALTIVY_PROVISIONER_CLIENT_SECRET }
    if (-not $token.access_token) { throw 'Não foi possível obter token administrativo.' }
    return @{ Authorization = "Bearer $($token.access_token)" }
}

function Find-ByName {
    param([string] $Uri, [string] $Name, [hashtable] $Headers, [switch] $Optional)
    $items = @(Invoke-RestMethod -NoProxy:$useNoProxy -Uri $Uri -Headers $Headers | Where-Object { $_.name -eq $Name })
    if ($Optional -and $items.Count -eq 0) { return $null }
    if ($items.Count -ne 1) { throw "'$Name' deve resolver exatamente um resultado." }
    return $items[0]
}

function Get-AuthorizationBase {
    param([hashtable] $Headers)
    $clients = @(Invoke-RestMethod -NoProxy:$useNoProxy -Uri "$KeycloakBaseUrl/admin/realms/$Realm/clients?clientId=altivy-api" -Headers $Headers)
    if ($clients.Count -ne 1) { throw 'Client altivy-api deve resolver exatamente um resultado.' }
    return "$KeycloakBaseUrl/admin/realms/$Realm/clients/$($clients[0].id)/authz/resource-server"
}

function Set-ReadPolicy {
    param([hashtable] $Headers, [string] $AuthzBase, [string] $PolicyId)
    $permission = Find-ByName -Uri "$AuthzBase/permission?name=$([Uri]::EscapeDataString($permissionName))" -Name $permissionName -Headers $Headers
    $resources = @(Invoke-RestMethod -NoProxy:$useNoProxy -Uri "$AuthzBase/policy/$($permission.id)/resources" -Headers $Headers | ForEach-Object { [string]$_._id })
    $scopes = @(Invoke-RestMethod -NoProxy:$useNoProxy -Uri "$AuthzBase/policy/$($permission.id)/scopes" -Headers $Headers | ForEach-Object { [string]$_.id })
    $body = @{
        id = $permission.id; name = $permission.name; type = 'resource'; logic = 'POSITIVE'
        decisionStrategy = $permission.decisionStrategy; resources = $resources; scopes = $scopes; policies = @($PolicyId)
    } | ConvertTo-Json -Depth 5 -Compress
    $null = Invoke-RestMethod -NoProxy:$useNoProxy -Method Put -Uri "$AuthzBase/permission/resource/$($permission.id)" `
        -Headers $Headers -ContentType 'application/json' -Body $body
}

function Get-ReadPolicyName {
    param([hashtable] $Headers, [string] $AuthzBase)
    $permission = Find-ByName -Uri "$AuthzBase/permission?name=$([Uri]::EscapeDataString($permissionName))" -Name $permissionName -Headers $Headers
    return @(Invoke-RestMethod -NoProxy:$useNoProxy -Uri "$AuthzBase/policy/$($permission.id)/associatedPolicies" -Headers $Headers | ForEach-Object { [string]$_.name })
}

function Restore-Owner {
    $headers = Get-AdminHeader
    $authzBase = Get-AuthorizationBase -Headers $headers
    $owner = Find-ByName -Uri "$authzBase/policy?name=$([Uri]::EscapeDataString($ownerPolicyName))" -Name $ownerPolicyName -Headers $headers
    Set-ReadPolicy -Headers $headers -AuthzBase $authzBase -PolicyId $owner.id
    $revoked = Find-ByName -Uri "$authzBase/policy?name=$([Uri]::EscapeDataString($revokedPolicyName))" -Name $revokedPolicyName -Headers $headers -Optional
    if ($revoked) { $null = Invoke-RestMethod -NoProxy:$useNoProxy -Method Delete -Uri "$authzBase/policy/$($revoked.id)" -Headers $headers }
    Write-Output "Permission '$permissionName' restaurada para '$ownerPolicyName'."
}

function Invoke-E2E {
    param([string] $Selector, [string] $DeniedVaultId)
    if ([string]::IsNullOrWhiteSpace($env:ALTIVY_E2E_USERNAME) -or [string]::IsNullOrWhiteSpace($env:ALTIVY_E2E_PASSWORD)) {
        throw 'Defina ALTIVY_E2E_USERNAME e ALTIVY_E2E_PASSWORD. Use --help.'
    }
    $arguments = @('run', '--rm', '--network', 'host')
    # O Podman injeta o proxy do host; o navegador precisa acessar o gateway local diretamente.
    if ($ContainerEngine -eq 'podman') { $arguments += '--http-proxy=false' }
    $arguments += @('--env', 'ALTIVY_E2E_USERNAME', '--env', 'ALTIVY_E2E_PASSWORD')
    if ($DeniedVaultId) { $arguments += @('--env', "ALTIVY_E2E_DENIED_VAULT_ID=$DeniedVaultId") }
    $arguments += @('--volume', "$(Join-Path $repository 'frontend/tests'):/app/tests:ro", $PlaywrightImage,
        '/app/tests/e2e/test_bff_session.py', "--base-url=$AppBaseUrl", '-k', $Selector, '-p', 'no:cacheprovider')
    & $ContainerEngine @arguments
    if ($LASTEXITCODE -ne 0) { throw "O cenário E2E '$Selector' falhou com código $LASTEXITCODE." }
}

if ($RestoreOnly) {
    Restore-Owner
    exit 0
}

$headers = Get-AdminHeader
$authzBase = Get-AuthorizationBase -Headers $headers
$currentPolicies = @(Get-ReadPolicyName -Headers $headers -AuthzBase $authzBase)
$ownerOnly = $currentPolicies.Count -eq 1 -and $currentPolicies[0] -eq $ownerPolicyName

if ($VerifyOnly) {
    Write-Output "Permission '$permissionName' somente com '$ownerPolicyName': $ownerOnly"
    exit 0
}

if (-not $ownerOnly) {
    throw "Permission '$permissionName' não está somente com '$ownerPolicyName'; execute -RestoreOnly ou o provisionamento antes do ensaio."
}

try {
    $revoked = Invoke-RestMethod -NoProxy:$useNoProxy -Method Post -Uri "$authzBase/policy/time" -Headers $headers `
        -ContentType 'application/json' -Body (@{
            name = $revokedPolicyName; type = 'time'; logic = 'POSITIVE'; decisionStrategy = 'UNANIMOUS'
            notBefore = '2999-01-01 00:00:00'
        } | ConvertTo-Json -Compress)
    Set-ReadPolicy -Headers $headers -AuthzBase $authzBase -PolicyId $revoked.id
    Write-Output "vault:read revogado temporariamente em '$resourceName'."
    Invoke-E2E -Selector 'denied_vault' -DeniedVaultId $VaultId
    Write-Output 'Negação 403 confirmada pelo gateway.'
}
finally {
    Restore-Owner
}

Invoke-E2E -Selector 'can_access_authorized_vault'
Write-Output 'Acesso restaurado confirmado pelo gateway.'
