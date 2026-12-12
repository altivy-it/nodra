---

description: "Tarefas da feature 014: gates de prontidão de release"
---

# Tarefas: Gates de prontidão de release

**Entrada**: Documentos de design em `/specs/014-gates-prontidao-release/`

**Pré-requisitos**: plan.md, spec.md, research.md, data-model.md e contracts/

**Organização**: Histórias em ordem crescente de esforço (P1 = mais fácil), conforme pedido do solicitante.

## Formato: `[ID] [P?] [Story] Descricao`

## Fase 1: Preparação

- [x] T001 Criar `docs/prontidao-release.md` com a matriz de gates (critérios da seção 14 de `docs/plano-mestre.md` e do gate da Fase 1 de `docs/evolucao-produto.md`), todos inicialmente `NOT RUN`, e a legenda de estados do `data-model.md`

---

## Fase 2: História 1 - Evidência de supply chain (P1)

**Teste independente**: seguir a evidência de scan/SBOM até a execução de CI.

- [x] T002 [US1] Registrar em `docs/prontidao-release.md` o gate de scan de vulnerabilidades e SBOM como `PASS`, citando `tools/scripts/validate-release-images.ps1` (Trivy HIGH/CRITICAL bloqueante, CycloneDX), o artifact `image-security` e a execução de CI da `main` usada como evidência
- [x] T003 [US1] Classificar na matriz os demais gates com a evidência atual (CI, specs, scripts), sem promover a `PASS` nada sem execução comprovada

---

## Fase 3: História 2 - E2E simulado no CI (P2)

**Teste independente**: o job `E2E Mocked` roda em pull request e compõe `Result`.

- [x] T004 [US2] Executar localmente a suíte `-m mocked` pela borda nginx (`deploy/e2e/nginx-mocked.conf`) e corrigir divergências entre a suíte e a UI atual, se houver, em `frontend/tests/e2e/test_folder_explorer_mocked.py`
- [x] T005 [US2] Adicionar o job `e2e-mocked` a `.github/workflows/ci.yml` (rede isolada, Angular, nginx e runner `lzocateli/playwright-e2e:0.1.0`, upload do relatório) e incluí-lo em `needs` e na avaliação do job `result`
- [x] T006 [US2] Atualizar `frontend/tests/e2e/README.md` com a referência ao job de CI
- [x] T007 [US2] Validar o workflow com actionlint e `tools/scripts/validate-repository.ps1`; registrar o gate de E2E na matriz

---

## Fase 4: História 3 - Índice reconstruível (P3)

**Teste independente**: com PostgreSQL real, a reconstrução restaura todas as notas e remove as projeções obsoletas.

- [x] T008 [US3] Adicionar `ListPathsAsync` a `backend/libs/application/Notes/INoteProjectionStore.cs` e implementá-lo em `backend/libs/infrastructure/data/PostgresNoteProjectionStore.cs`
- [x] T009 [US3] Reescrever `backend/libs/application/Notes/RebuildNoteProjectionCommandHandler.cs`: abortar se o vault não existir no disco, fazer upsert de todas as notas e remover as projeções obsoletas somente depois de reconfirmar a ausência via `INoteStore.FindAsync`; retornar o resultado com contagens
- [x] T010 [P] [US3] Atualizar `backend/tests/Nodra.Backend.Application.UnitTests/Notes/RebuildNoteProjectionCommandHandlerTests.cs` cobrindo a remoção de obsoletas, a preservação de nota criada durante a execução e o vault ausente
- [x] T011 [US3] Criar `backend/apps/worker/Notes/RebuildProjectionCommand.cs` (parser e execução conforme `contracts/rebuild-projection-cli.md`) e despachar o comando em `backend/apps/worker/Program.cs` sem iniciar serviços em background; registrar o handler e as dependências no DI do worker
- [x] T012 [P] [US3] Criar `backend/tests/Nodra.Notes.Worker.UnitTests/Notes/RebuildProjectionCommandTests.cs` para os argumentos válidos e inválidos
- [x] T013 [US3] Criar `backend/tests/Nodra.Backend.Infra.Data.Postgres.IntegrationTests/NoteProjectionRebuildIntegrationTests.cs` com PostgreSQL real e filesystem real (projeção apagada, corrompida e obsoleta)
- [x] T014 [US3] Documentar o comando em `docs/runbooks/recuperacao-self-hosted.md`, executar os testes em container e registrar o gate na matriz

---

## Fase 5: História 4 - Backup e restauração (P4)

- [x] T015 [US4] Subir o laboratório (`tools/scripts/start-local-lab.ps1`), executar o backup e `tools/scripts/test-self-hosted-recovery.ps1` em ambiente limpo e registrar as contagens agregadas na matriz

---

## Fase 6: História 5 - Autenticação e revogação (P5)

- [x] T016 [US5] Executar no laboratório os cenários de sessão/logout (`frontend/tests/e2e/test_bff_session.py`) e de revogação (`tools/scripts/test-keycloak-revocation.ps1`) e registrar o resultado na matriz

---

## Fase 7: História 6 - Candidata em homologação (P6)

- [x] T017 [US6] Criar `deploy/hooks/nodra-deploy-hook.sh` conforme `contracts/nodra-deploy-hook.md`, com `--help`, validação de manifesto e recusa de imagem externa
- [x] T018 [US6] Testar o hook em laboratório com manifesto sintético (aceite e rejeição) e atualizar `docs/runbooks/deploy-projeto.md`
- [ ] T019 [US6] Após o cadastro dos secrets de `quality` pelo operador e a instalação do hook na VM, disparar `gw-preview.yml` e registrar o gate de preview da `0.2.0`

---

## Fase 8: História 7 - Baseline de desempenho (P7)

- [x] T020 [US7] Gerar um vault sintético de referência, medir abertura, salvamento e listagem no laboratório e registrar os percentis em `docs/performance/` e na matriz

---

## Fase 9: História 8 - Infraestrutura compartilhada (P8)

**Objetivo**: testes e rotas do Nodra sobre o PostgreSQL e o gateway do `architecture-knowledge-base`, com aliases e prefixo Nodra.

- [x] T022 [US8] Criar `deploy/nginx.nodra.locations` (rotas `/nodra`, `301` de `/notes`, smoke `/nodra/_upgrade-smoke/health/live`) e publicar a cópia em `architecture-knowledge-base/platforms/identity/gateway/conf.d/nodra.locations`, incluída por `identity.conf`; validar com `nginx -t` em container
- [x] T023 [US8] Renomear os aliases `notes-web`/`notes-bff` para `nodra-web`/`nodra-bff` em `deploy/self-hosted/compose.yaml` e `deploy/e2e/docker-compose-nodra.yaml`, atualizar `deploy/self-hosted/README.md` e registrar a revisão em `specs/010-renomeacao-nodra/contracts/compatibilidade.md`
- [x] T024 [US8] Reescrever `deploy/e2e/compose-upgrade-test.yaml` e `tools/scripts/test-self-hosted-upgrade.ps1` sem PostgreSQL/nginx próprios (database e role efêmeros no PostgreSQL compartilhado; smoke pelo gateway compartilhado), com override `deploy/e2e/compose-upgrade-test.podman.yaml`, e remover `deploy/e2e/nginx-api-smoke.conf`
- [x] T025 [US8] Executar o ensaio de upgrade no laboratório Podman sobre a plataforma `altivy-identity`, confirmar teardown sem resíduos e registrar a evidência em `docs/runbooks/recuperacao-self-hosted.md`
- [x] T026 [US8] Renomear AltivyNotes para Nodra no `architecture-knowledge-base` (manifesto `products/nodra.json`, documentação, ADR 0001, scripts de tema/OIDC, política GitHub e `projects/nodra/`) em branch e PR próprios

---

## Fase 10: Fechamento

- [ ] T021 Revisar a matriz: nenhum gate desta feature em `FAIL` sem waiver formal; atualizar `Status` da spec

## Dependências

- T001 antes de todas as demais.
- US1 → US2 → US3 em sequência só pela matriz compartilhada; o código é independente.
- T019 depende de T017, T018 e de ação humana (secrets e instalação na VM).
- T015, T016 e T020 dependem do laboratório em execução.
- T024 depende de T022 (rota de smoke no gateway); T025 depende de T023 e T024 e da plataforma `altivy-identity` em execução.
