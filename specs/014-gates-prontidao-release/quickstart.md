# Quickstart: validação dos gates de prontidão

Todos os comandos rodam a partir da raiz do repositório e usam containers.

## P1: matriz e supply chain

Abra `docs/prontidao-release.md` e siga a evidência do gate de scan/SBOM até o
artifact `image-security` da execução de CI do commit indicado.

## P2: E2E simulado no CI

Abra um pull request. O job **E2E Mocked** deve passar e o check **Result**
depende dele. Para reproduzir localmente, siga `frontend/tests/e2e/README.md`,
seção "Executar cenários com API simulada".

## P3: reconstrução da projeção

```bash
# testes unitários e de integração (PostgreSQL real, conforme ci.yml)
dotnet test backend/tests/Nodra.Backend.Application.UnitTests --filter RebuildNoteProjection
dotnet test backend/tests/Nodra.Notes.Worker.UnitTests --filter RebuildProjectionCommand
dotnet test backend/tests/Nodra.Backend.Infra.Data.Postgres.IntegrationTests --filter NoteProjectionRebuild

# laboratório
podman compose -p nodra-lab run --rm --no-deps worker rebuild-projection <vaultId>
```

Resultado esperado: a saída mostra o número de notas e de remoções; uma segunda
execução imediata reporta `removidas=0`.

## P4: backup e restauração

```bash
pwsh -NoProfile -File tools/scripts/test-self-hosted-recovery.ps1 -DataRoot <raiz-do-laboratório>
```

Registre na matriz as contagens agregadas e a data.

## P5: revogação

Com o laboratório em execução, execute o cenário de revogação documentado em
`tools/scripts/test-keycloak-revocation.ps1 --help` e registre o resultado.

## P6: hook de deploy

Teste o `apply` e o `check` no laboratório com um manifesto sintético e
confirme a rejeição de imagem externa. Depois, com os secrets de `quality`
cadastrados, dispare `gw-preview.yml` na `main`.

## P7: desempenho

Execute o benchmark contra o laboratório e registre os percentis em
`docs/performance/`.
