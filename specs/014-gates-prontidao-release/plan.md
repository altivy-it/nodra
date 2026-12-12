# Plano de Implementação: Gates de prontidão de release

**Branch**: `014-gates-prontidao-release` | **Data**: 2026-11-24 | **Spec**: [spec.md](./spec.md)

**Entrada**: Especificação da funcionalidade em `/specs/014-gates-prontidao-release/spec.md`

> Redija este plano e todos os artefatos derivados em português brasileiro (pt-BR). Preserve nomes de código, caminhos, comandos e identificadores técnicos.

## Resumo

Fechar, em ordem crescente de esforço, os gates de prontidão que não dependem
das funcionalidades de produto em rascunho:

1. **P1:** matriz de gates versionada em `docs/prontidao-release.md`, com a
   evidência de scan e SBOM, que já existe em `validate-release-images.ps1`
   (Trivy 0.72.0, HIGH/CRITICAL bloqueante, CycloneDX) e no artifact
   `image-security`.
2. **P2:** job `e2e-mocked` no `ci.yml`, que sobe Angular e nginx em rede Docker
   isolada, executa `lzocateli/playwright-e2e:0.1.0 -m mocked` pela borda e entra
   no check `Result`.
3. **P3:** comando one-shot `rebuild-projection <vaultId>` no worker. Ele usa um
   `RebuildNoteProjectionCommandHandler` que faz upsert de todas as notas do
   disco e remove as projeções obsoletas depois de reconfirmar a ausência no
   disco. Inclui teste de integração com PostgreSQL real e runbook.
4. **P4 e P5:** executar `test-self-hosted-recovery.ps1` e os cenários de
   revogação no laboratório Podman e registrar a evidência na matriz.
5. **P6:** hook `deploy/hooks/nodra-deploy-hook.sh` (`apply`/`check`), derivado
   do hook do Dokpod, com backup, migrations e recusa de imagens externas.
6. **P7:** benchmark de abertura, salvamento e listagem no laboratório.
7. **P8 (acréscimo de 2026-12-11):** rotas do Nodra em `deploy/nginx.nodra.locations`,
   incluídas pelo gateway compartilhado; aliases `nodra-web`/`nodra-bff`; ensaio
   de upgrade sobre o PostgreSQL e o gateway do `architecture-knowledge-base`,
   com database/role efêmeros criados pelo socket local do container
   compartilhado (sem ler secrets) e smoke por uma rota de liveness dedicada.

## Contexto Tecnico

**Linguagem/Versão**: C# / .NET 10 (worker e libs), Bash e PowerShell 7 (scripts), YAML (GitHub Actions)

**Dependências Principais**: EF Core/Npgsql já existentes; imagens `lzocateli/angular-cli:22.1.0-node24.15.0-bookworm`, `lzocateli/nginx:1.28.0-bookworm` e `lzocateli/playwright-e2e:0.1.0`, todas já em uso. Nenhuma dependência nova.

**Persistência**: arquivos Markdown canônicos; `altivy.note_projections` no PostgreSQL como projeção reconstruível.

**Testes**: `Nodra.Backend.Application.UnitTests` (handler), `Nodra.Backend.Infra.Data.Postgres.IntegrationTests` (rebuild com PostgreSQL real), `Nodra.Notes.Worker.UnitTests` (parser de comando), Playwright `-m mocked`.

**Plataforma Alvo**: containers Podman/Docker; acesso somente pela borda nginx.

**Tipo de Projeto**: monorepo web (Angular, BFF, API, worker).

**Metas de Desempenho**: reconstrução linear no número de notas; sem meta nova além das do plano mestre (P7 mede).

**Restrições**: nenhuma escrita no vault durante a reconstrução; nenhum secret lido ou exibido; deploy só com autorização explícita.

**Escala/Escopo**: 7 gates; P1–P3 entregáveis sem dependências externas; P4–P5 dependem do laboratório; P6 depende dos secrets de `quality`.

## Verificação da Constituição

| Princípio | Atendimento |
|---|---|
| I. Integridade e portabilidade dos dados | A reconstrução lê o vault e escreve só a projeção; antes de remover, reconfirma a ausência no disco; o vault indisponível aborta sem remover nada. |
| II. Identidade e autorização externas | O comando de reconstrução é operacional (execução no container do worker), não é exposto por HTTP e não cria política de autorização. |
| III. Segurança e privacidade | Os logs registram contagens, nunca conteúdo de notas; a evidência de restore e revogação usa só agregados; o hook recusa imagens fora de `ghcr.io/altivy-it`. |
| IV. Arquitetura modular | A regra fica em `backend/libs/application`, o acesso a dados em `backend/libs/infrastructure`, e o host `apps/worker` só compõe. |
| V. Qualidade verificável e pt-BR | Testes unitários e de integração reais; E2E no CI; documentação em pt-BR. |

Resultado: **aprovado**, sem violações.

## Estrutura do Projeto

### Documentação desta Funcionalidade

```text
specs/014-gates-prontidao-release/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── rebuild-projection-cli.md
│   └── nodra-deploy-hook.md
└── tasks.md
```

### Código-Fonte (raiz do repositório)

```text
backend/
├── apps/worker/Program.cs                                   # despacho do comando one-shot
├── apps/worker/Notes/RebuildProjectionCommand.cs            # parser/execução do comando
├── libs/application/Notes/INoteProjectionStore.cs           # + ListPathsAsync
├── libs/application/Notes/RebuildNoteProjectionCommandHandler.cs
├── libs/infrastructure/data/PostgresNoteProjectionStore.cs
└── tests/
    ├── Nodra.Backend.Application.UnitTests/Notes/RebuildNoteProjectionCommandHandlerTests.cs
    ├── Nodra.Backend.Infra.Data.Postgres.IntegrationTests/NoteProjectionRebuildIntegrationTests.cs
    └── Nodra.Notes.Worker.UnitTests/Notes/RebuildProjectionCommandTests.cs

.github/workflows/ci.yml                                     # job e2e-mocked + Result
deploy/hooks/nodra-deploy-hook.sh                            # P6
deploy/nginx.nodra.locations                                 # P8: rotas no gateway compartilhado
deploy/e2e/compose-upgrade-test.yaml                         # P8: ensaio sobre a infra compartilhada
deploy/e2e/compose-upgrade-test.podman.yaml                  # P8: override Podman
tools/scripts/test-self-hosted-upgrade.ps1                   # P8
docs/prontidao-release.md                                    # matriz de gates
docs/runbooks/recuperacao-self-hosted.md                     # comando de reconstrução
frontend/tests/e2e/README.md                                 # referência ao job de CI
```

**Decisão de Estrutura**: A regra de reconstrução fica na camada de aplicação,
e o worker, que já tem acesso ao vault e ao PostgreSQL, expõe o gatilho como
comando one-shot. Isso evita um novo endpoint HTTP e uma nova superfície de
autorização.

## Registro de Complexidade

Sem violações.
