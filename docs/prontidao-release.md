# Prontidão de release

Matriz viva dos gates para a primeira versão estável (`1.0.0`) do Nodra. Os
critérios vêm da seção 14 do [plano mestre](plano-mestre.md#14-critérios-para-o-primeiro-release-estável)
e do gate de saída da Fase 1 da [evolução do produto](evolucao-produto.md#5-fase-1---mvp-pessoal-utilizável).
A feature [014-gates-prontidao-release](../specs/014-gates-prontidao-release/spec.md)
mantém esta matriz.

## Estados

| Estado | Significado |
|---|---|
| `PASS` | Há evidência verificável e aprovada. |
| `FAIL` | Bloqueia a release. |
| `WAIVED` | Risco aceito, com responsável, motivo e prazo. |
| `NOT RUN` | Sem evidência; não equivale a sucesso. |

Uma evidência expirada (por exemplo, artifact de CI removido por retenção)
devolve o gate a `NOT RUN`.

## Decisão atual

**NO-GO** para `1.0.0`. Funcionalidades essenciais do MVP ainda não existem e há
gates `FAIL` e `NOT RUN` obrigatórios.

## Matriz

| ID | Critério | Estado | Evidência | Data |
|---|---|---|---|---|
| G01 | Imagens com tags imutáveis, SBOM e scan de vulnerabilidades | `NOT RUN` | Mecanismo: `tools/scripts/validate-release-images.ps1` (Trivy 0.72.0 por digest, `--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`, SBOM CycloneDX por imagem), repetido em `publish.yml` (`release-image-security`), proveniência via `actions/attest-build-provenance`. O artifact `image-security` de `67c4287` expirou em 2026-12-08; novas CVEs nas bases foram corrigidas em [ci-imagens-cves-dotnet-10-0-16](../.specify/bugs/ci-imagens-cves-dotnet-10-0-16/fix.md) (scan local limpo nas cinco imagens). Volta a `PASS` com o job `Container Images` verde no PR #41 | 2026-12-11 |
| G02 | Fluxos essenciais funcionam em Docker/Podman e Linux | `FAIL` | Busca, wiki links/backlinks, anexos, autosave e command palette não implementados; dependem da revisão humana das specs 001–008 | 2026-11-24 |
| G03 | Testes E2E essenciais estáveis | `PASS` | Suíte `-m mocked` pela borda nginx: 33/33 aprovados em duas execuções locais consecutivas (Podman); job `e2e-mocked` adicionado ao `ci.yml` e exigido pelo `result`, com relatório no artifact `e2e-mocked`; E2E com serviços reais segue em G07 | 2026-11-24 |
| G04 | Índice reconstruível integralmente a partir do vault | `PASS` | Comando one-shot `rebuild-projection <vaultId>` do worker (`backend/apps/worker/Notes/RebuildProjectionCommand.cs`); `NoteProjectionRebuildIntegrationTests` com PostgreSQL e filesystem reais (projeção apagada/obsoleta reconstruída; vault ausente preserva a projeção) e testes unitários aprovados em container; runbook em `docs/runbooks/recuperacao-self-hosted.md` | 2026-11-24 |
| G05 | Busca, backlinks e grafo consistentes após mover e renomear | `FAIL` | Funcionalidades ainda não implementadas | 2026-11-24 |
| G06 | Nenhum cenário conhecido sobrescreve conteúdo silenciosamente | `PASS` | Gravações com ETag/`If-Match`; conflitos cobertos por `FileSystemNoteStoreIntegrationTests`, `FileSystemFolderStoreIntegrationTests` (filesystem real) e `ApiContractTests`, executados no CI de `67c4287` | 2026-11-24 |
| G07 | Login OIDC, logout, revogação e autorização fina testados | `PASS` | Laboratório pelo gateway `https://localhost:7443/nodra`: `frontend/tests/e2e/test_bff_session.py` 12/12 (anônimo sem tokens, login, logout, vault negado com 403 problem+json, catálogo filtrado, autosave, persistência após recriação, SignalR); `tools/scripts/test-keycloak-revocation.ps1`, reescrito para o modelo UMA por vault, comprovou 403 imediato após revogar `vault:read` e acesso restaurado | 2026-11-24 |
| G08 | Backup e restauração executados em ambiente limpo | `PASS` | Snapshot coordenado do boot do laboratório (writers parados, dump + archive de `vaults/`/`bff-keys/` + checksums) restaurado por `tools/scripts/test-self-hosted-recovery.ps1` em container efêmero sem rede: 5 vaults, bundle atual aplicado pelo `altivy_migrator`, `altivy_runtime` sem DDL; o ensaio corrigiu o nome do database efêmero (`altivy`) exigido pelo bootstrap | 2026-11-24 |
| G09 | Controles críticos de segurança com testes automatizados | `PASS` | `KeycloakAuthorizationDecisionServiceTests`, `OriginValidationMiddlewareTests`, `BearerTokenRelayHandlerTests`, `NotePathTests` e `FolderPathTests` no CI; Gitleaks no histórico completo; secret scanning e push protection ativos | 2026-11-24 |
| G10 | Métricas de desempenho acordadas atendidas | `PASS` | [Baseline de notas](performance/baseline-notas.md) no laboratório, pela borda nginx, com 1.000 notas sintéticas e 200 amostras: abrir com p95 de 14,6 ms (meta 500 ms) e salvar com p95 de 26,6 ms (meta 750 ms); teste opt-in `frontend/tests/e2e/test_notes_performance.py`. Repetir na VM `quality` | 2026-11-24 |
| G11 | Documentação de instalação, atualização e recuperação completa | `NOT RUN` | Runbooks existem em `docs/runbooks/`; falta validá-los contra uma instalação real | 2026-11-24 |
| G12 | Candidata validada em homologação (`quality`) | `FAIL` | Hook `deploy/hooks/nodra-deploy-hook.sh` homologado em laboratório (rejeições, apply, check, idempotência e restore do backup); pendentes: instalação na VM `quality`, secrets SSH do environment e Preview gate do PR #38 | 2026-11-24 |
| G13 | Nenhuma vulnerabilidade crítica conhecida | `NOT RUN` | Depende da nova evidência de G01 no CI; scan local de 2026-12-11 sem achados `HIGH,CRITICAL` corrigíveis | 2026-12-11 |
| G14 | Piloto: feedback de uso diário e métricas da Fase 1 | `NOT RUN` | Depende de G02 | 2026-11-24 |

## Conformidade com a infraestrutura compartilhada

Em 2026-12-11 (história 8 da spec 014), o ensaio de upgrade deixou de criar
PostgreSQL e nginx próprios e passou a usar a plataforma `altivy-identity` do
`architecture-knowledge-base`. As rotas do Nodra no gateway têm fonte em
`deploy/nginx.nodra.locations`, e os aliases em `identity-global` são
`nodra-web`/`nodra-bff`. Evidência em
[recuperação self-hosted](runbooks/recuperacao-self-hosted.md#evidencia-do-ensaio).

## Waivers

Nenhum.
