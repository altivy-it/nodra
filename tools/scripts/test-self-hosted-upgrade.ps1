<#
.SYNOPSIS
Testa upgrade de schema e rollback de API sobre a infraestrutura compartilhada.
.DESCRIPTION
Cria bundle de migrations da revisao anterior, cria database e role efemeros no
PostgreSQL compartilhado do architecture-knowledge-base (projeto Compose
altivy-identity), migra ate a fronteira escolhida, aplica o bundle atual e
executa liveness do API antigo somente pelo gateway nginx compartilhado, na rota
/nodra/_upgrade-smoke/health/live. Nenhum PostgreSQL ou nginx proprio e criado;
nenhum dado, secret ou container Production e reutilizado. O teardown remove
containers, database e role efemeros.
.PARAMETER PreviousCommit
Commit Git local da versao de migrations anterior, com seus sources completos.
.PARAMETER PreviousMigration
Migration final que representa o schema de origem.
.PARAMETER PreviousApiImage
Imagem API anterior ja presente localmente e fixada por digest OCI.
.PARAMETER CurrentMigrationImage
Imagem do bundle atual ja presente localmente. Padrao: nodra-migrations:0.1.0.
.PARAMETER IdentityProject
Projeto Compose da plataforma compartilhada. Padrao: altivy-identity.
.PARAMETER TlsCaPath
CA que assina o certificado do gateway compartilhado. Padrao: ALTIVY_TLS_CA_PATH.
.PARAMETER ProjectName
Nome do projeto Compose efemero. Padrao: ID aleatorio nodra-p04-*.
.PARAMETER RemainingArguments
Aceita literalmente --help.
.EXAMPLE
./tools/scripts/test-self-hosted-upgrade.ps1 -PreviousCommit 69431f03b72703983c3e2ad0df49cf1a9b5385c1 -PreviousMigration 20260928234000_AddTrashAuditEvents -PreviousApiImage lzocateli/altivy-api@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef -TlsCaPath ~/.local/share/nodra-lab/certs/rootCA.pem
.INPUTS
Somente fontes Git e imagens locais. Gera senha sintetica em memoria para o role efemero.
.OUTPUTS
Contagens de migrations e resultado do smoke. Nao imprime dados das tabelas ou logs de conteudo.
.NOTES
Requer PowerShell 7.4+, Docker Compose v2 (ou podman compose com provider Compose v2;
em Podman aplica deploy/e2e/compose-upgrade-test.podman.yaml),
imagens de teste locais, acesso ao commit anterior no object database Git e a
plataforma altivy-identity em execucao com o gateway carregando
deploy/nginx.nodra.locations (copia em conf.d/nodra.locations). O SQL
administrativo usa o socket local do container PostgreSQL compartilhado; nenhum
arquivo de secret e lido. Execucoes sao seriais: o alias nodra-upgrade-api e unico.
.LINK
../../docs/runbooks/recuperacao-self-hosted.md
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [ValidatePattern('^[a-fA-F0-9]{7,40}$')][string] $PreviousCommit,
    [ValidatePattern('^[0-9]{14}_[A-Za-z0-9_]+$')][string] $PreviousMigration,
    [ValidatePattern('^[A-Za-z0-9./_-]+@sha256:[a-f0-9]{64}$')][string] $PreviousApiImage,
    [string] $CurrentMigrationImage = 'nodra-migrations:0.1.0',
    [ValidatePattern('^[a-z0-9][a-z0-9_-]{0,48}$')][string] $IdentityProject = 'altivy-identity',
    [string] $TlsCaPath = $env:ALTIVY_TLS_CA_PATH,
    [ValidatePattern('^[a-z0-9][a-z0-9_-]{0,48}$')][string] $ProjectName,
    [Parameter(ValueFromRemainingArguments)][string[]] $RemainingArguments
)
if ($RemainingArguments -contains '--help') { Get-Help $PSCommandPath -Full; return }
if ($RemainingArguments.Count -gt 0) { throw 'Argumento desconhecido. Use --help.' }
$ErrorActionPreference = 'Stop'
$repository = Split-Path (Split-Path $PSScriptRoot)
Push-Location $repository
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('nodra-p04-upgrade-' + [Guid]::NewGuid().ToString('N'))
$previousMigrationImage = $null
$compose = @()
$savedEnvironment = @{}
$sharedPostgres = $null
$testDatabase = $null
$databaseCreated = $false

function Set-TestEnvironment {
    param([string] $Name, [string] $Value)
    if (-not $savedEnvironment.ContainsKey($Name)) {
        $savedEnvironment[$Name] = [Environment]::GetEnvironmentVariable($Name,'Process')
    }
    [Environment]::SetEnvironmentVariable($Name,$Value,'Process')
}

function Invoke-Docker {
    param([string[]] $Arguments, [switch] $Capture, [switch] $Quiet)
    $localPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $result = & docker @Arguments 2>&1
        $nativeExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $localPreference }
    if ($nativeExit -ne 0) {
        $diagnostics = @($result | ForEach-Object { [string]$_ } | Where-Object {
            $_ -match '(?i)(error|failed|denied|refused|invalid|unable|cannot|curl:)'
        } | Select-Object -Last 3 | ForEach-Object { [regex]::Replace($_,'(?i)(Password=)[^;\s]+','$1[REDACTED]') })
        if ($diagnostics.Count) { throw "Upgrade isolado falhou: $($diagnostics -join ' | ')" }
        throw 'Upgrade isolado falhou; nenhum dado Production foi acessado. Use --help.'
    }
    if ($Capture) { return ($result | Out-String).Trim() }
    if (-not $Quiet) { foreach ($line in $result) { Write-Host $line } }
}

function Invoke-SharedPsql {
    # SQL vai por stdin ao socket local do PostgreSQL compartilhado, com o role
    # administrativo do proprio container; senhas nunca aparecem em argv.
    param([Parameter(Mandatory)][string] $Database, [Parameter(Mandatory)][string] $Sql, [switch] $Capture)
    $localPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $result = $Sql | & docker exec -i $sharedPostgres sh -c 'exec psql -XAtq -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$1"' psql $Database 2>&1
        $nativeExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $localPreference }
    if ($nativeExit -ne 0) { throw 'SQL no PostgreSQL compartilhado falhou; consulte --help.' }
    if ($Capture) { return ($result | Out-String).Trim() }
}

function Get-ImageId {
    param([string] $Image)
    $imageId = Invoke-Docker -Arguments @('image','inspect',$Image,'--format','{{.Id}}') -Capture
    if ($imageId -notmatch '^(sha256:)?[a-f0-9]{64}$') { throw 'Imagem de teste nao esta presente no Docker local.' }
    return $imageId
}

function Get-SharedContainer {
    param([Parameter(Mandatory)][string] $Service)
    $ids = @((Invoke-Docker -Arguments @('ps','--filter',"label=com.docker.compose.project=$IdentityProject",
        '--filter',"label=com.docker.compose.service=$Service",'--format','{{.ID}}') -Capture) -split "`r?`n" |
        Where-Object { $_ })
    if ($ids.Count -ne 1) {
        throw "Servico $Service da plataforma $IdentityProject nao esta em execucao. Inicie o architecture-knowledge-base/platforms/identity."
    }
    return $ids[0]
}

try {
    if (-not $PreviousCommit -or -not $PreviousMigration -or -not $PreviousApiImage) {
        throw 'Informe -PreviousCommit, -PreviousMigration e -PreviousApiImage. Use --help.'
    }
    if (-not $TlsCaPath -or -not (Test-Path -LiteralPath $TlsCaPath -PathType Leaf)) {
        throw 'Informe -TlsCaPath (ou ALTIVY_TLS_CA_PATH) com a CA do gateway compartilhado. Use --help.'
    }
    $TlsCaPath = (Resolve-Path -LiteralPath $TlsCaPath).Path
    $previousCommitHash = (& git rev-parse "$PreviousCommit^{commit}").Trim()
    if ($LASTEXITCODE -ne 0 -or $previousCommitHash -notmatch '^[a-f0-9]{40}$') {
        throw 'Commit anterior nao existe no object database Git local.'
    }
    $previousApiId = Invoke-Docker -Arguments @('image','inspect',$PreviousApiImage,'--format','{{.Id}}') -Capture
    if ($previousApiId -notmatch '^(sha256:)?[a-f0-9]{64}$') { throw 'Imagem API anterior nao esta presente no Docker local.' }
    $currentMigrationId = Get-ImageId $CurrentMigrationImage

    $sharedPostgres = Get-SharedContainer -Service 'postgres'
    $sharedGateway = Get-SharedContainer -Service 'gateway'
    $postgresImageId = Invoke-Docker -Arguments @('inspect',$sharedPostgres,'--format','{{.Image}}') -Capture
    $gatewayIp = Invoke-Docker -Arguments @('inspect',$sharedGateway,'--format','{{with index .NetworkSettings.Networks "identity-global"}}{{.IPAddress}}{{end}}') -Capture
    if ($gatewayIp -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$') { throw 'Gateway compartilhado nao esta na rede identity-global.' }
    $loadedRoutes = Invoke-Docker -Arguments @('exec',$sharedGateway,'nginx','-T') -Capture
    if ($loadedRoutes -notmatch '/nodra/_upgrade-smoke/health/live') {
        throw 'O gateway compartilhado nao inclui conf.d/nodra.locations; sincronize deploy/nginx.nodra.locations no architecture-knowledge-base e recarregue o nginx.'
    }
    $concurrent = Invoke-Docker -Arguments @('ps','--filter','label=com.docker.compose.service=rollback-api','--format','{{.Names}}') -Capture
    if ($concurrent) { throw 'Outro ensaio de upgrade esta em execucao (alias nodra-upgrade-api em uso).' }

    $migrationSource = "backend/libs/infrastructure/data/Migrations/$PreviousMigration.cs"
    $null = & git cat-file -e "${previousCommitHash}:$migrationSource" 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Migration baseline nao existe no commit anterior.' }

    New-Item -ItemType Directory -Path $testRoot | Out-Null
    $sourceArchive = Join-Path $testRoot 'previous-source.tar'
    $previousSource = Join-Path $testRoot 'previous-source'
    New-Item -ItemType Directory -Path $previousSource | Out-Null
    & git archive --format=tar --output=$sourceArchive $previousCommitHash
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar archive do commit anterior.' }
    & tar -xf $sourceArchive -C $previousSource
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao extrair o commit anterior em diretorio temporario.' }

    $previousMigrationImage = 'nodra-migrations:p04-' + $previousCommitHash.Substring(0,7) + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
    $dockerfile = Join-Path $repository 'deploy/production/migrations.Dockerfile'
    Invoke-Docker -Arguments @(
        'build','--file',$dockerfile,'--build-arg',"IMAGE_VERSION=0.0.0-p04.$($previousCommitHash.Substring(0,7))",
        '--tag',$previousMigrationImage,$previousSource
    )

    if (-not $ProjectName) { $ProjectName = 'nodra-p04-' + [Guid]::NewGuid().ToString('N').Substring(0,8) }
    $testDatabase = 'nodra_p04_' + [Guid]::NewGuid().ToString('N').Substring(0,12)
    $syntheticPassword = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
    $existing = Invoke-SharedPsql -Database 'postgres' -Capture -Sql "SELECT count(*) FROM pg_database WHERE datname = '$testDatabase'; SELECT count(*) FROM pg_roles WHERE rolname = '$testDatabase';"
    if (($existing -split "`r?`n") -ne '0') { throw 'Database ou role efemero ja existe; recusa sobrescrever.' }
    $databaseCreated = $true
    Invoke-SharedPsql -Database 'postgres' -Sql @"
CREATE ROLE $testDatabase LOGIN PASSWORD '$syntheticPassword' NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
CREATE DATABASE $testDatabase OWNER $testDatabase;
REVOKE ALL ON DATABASE $testDatabase FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE $testDatabase TO $testDatabase;
"@

    $compose = @('compose','-p',$ProjectName,'-f','deploy/e2e/compose-upgrade-test.yaml')
    if ((Invoke-Docker -Arguments @('--version') -Capture) -match '(?i)podman') {
        $compose += @('-f','deploy/e2e/compose-upgrade-test.podman.yaml')
    }
    Set-TestEnvironment 'P04_TEST_DATABASE' $testDatabase
    Set-TestEnvironment 'P04_TEST_USER' $testDatabase
    Set-TestEnvironment 'P04_TEST_PASSWORD' $syntheticPassword
    Set-TestEnvironment 'P04_CURRENT_MIGRATIONS_IMAGE' $CurrentMigrationImage
    Set-TestEnvironment 'P04_PREVIOUS_MIGRATIONS_IMAGE' $previousMigrationImage
    Set-TestEnvironment 'P04_ROLLBACK_API_IMAGE' $PreviousApiImage
    Set-TestEnvironment 'P04_GATEWAY_IP' $gatewayIp
    Set-TestEnvironment 'P04_TLS_CA_PATH' $TlsCaPath

    Invoke-Docker -Arguments ($compose + @('config','--quiet')) -Quiet
    Invoke-Docker -Arguments ($compose + @('--profile','upgrade','run','--no-deps','--rm','previous-migrator',$PreviousMigration))

    $historyBefore = Invoke-SharedPsql -Database $testDatabase -Capture -Sql 'SELECT count(*) FROM altivy."__EFMigrationsHistory"'
    $schemaQuery = "SELECT string_agg(table_name||'.'||column_name||':'||udt_name, '|' ORDER BY table_name,ordinal_position) FROM information_schema.columns WHERE table_schema='altivy'"
    $schemaBefore = Invoke-SharedPsql -Database $testDatabase -Capture -Sql $schemaQuery
    $fixtureId = 'lab-p04-' + [Guid]::NewGuid().ToString('N')
    $insert = "INSERT INTO altivy.`"vaults`" (`"Id`", `"Name`", state) VALUES ('$fixtureId', 'Synthetic P04', 2)"
    Invoke-SharedPsql -Database $testDatabase -Sql $insert
    Invoke-Docker -Arguments ($compose + @('--profile','upgrade','run','--no-deps','--rm','migrator'))

    $historyAfter = Invoke-SharedPsql -Database $testDatabase -Capture -Sql 'SELECT count(*) FROM altivy."__EFMigrationsHistory"'
    $newestMigration = Invoke-SharedPsql -Database $testDatabase -Capture -Sql 'SELECT "MigrationId" FROM altivy."__EFMigrationsHistory" ORDER BY "MigrationId" DESC LIMIT 1'
    $vaultCount = Invoke-SharedPsql -Database $testDatabase -Capture -Sql "SELECT count(*) FROM altivy.`"vaults`" WHERE `"Id`"='$fixtureId'"
    $schemaAfter = Invoke-SharedPsql -Database $testDatabase -Capture -Sql $schemaQuery
    if ([int]$historyAfter -le [int]$historyBefore -or $newestMigration -le $PreviousMigration -or
        $vaultCount -ne '1' -or $schemaBefore -cne $schemaAfter) {
        throw 'Migração atual alterou schema inesperadamente ou não preservou o fixture.'
    }
    Write-Host "Upgrade isolado passou: $historyBefore -> $historyAfter migrations; fixture e schema preservados."
    Write-Host "PostgreSQL compartilhado $postgresImageId; bundle atual $currentMigrationId; API anterior $PreviousApiImage."

    Invoke-Docker -Arguments ($compose + @('up','-d','rollback-api'))
    Invoke-Docker -Arguments ($compose + @('--profile','upgrade','run','--rm','--no-deps','smoke'))
    Write-Host 'API anterior saudável após upgrade e acessível somente por /health/live via gateway compartilhado.'
} finally {
    if ($compose.Count -gt 0) {
        try { Invoke-Docker -Arguments ($compose + @('down','--remove-orphans')) -Quiet } catch { Write-Warning 'Teardown do Compose de teste requer verificação manual.' }
    }
    if ($databaseCreated -and $sharedPostgres -and $testDatabase) {
        try {
            Invoke-SharedPsql -Database 'postgres' -Sql "DROP DATABASE IF EXISTS $testDatabase WITH (FORCE); DROP ROLE IF EXISTS $testDatabase;"
        } catch { Write-Warning "Remova manualmente o database e o role efemeros $testDatabase do PostgreSQL compartilhado." }
    }
    foreach ($name in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process') }
    if ($previousMigrationImage) {
        try { Invoke-Docker -Arguments @('image','rm',$previousMigrationImage) -Quiet } catch { Write-Warning 'A imagem temporária do migrator antigo permaneceu no cache local.' }
    }
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
    Pop-Location
}