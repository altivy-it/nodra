# Pesquisa: Gates de prontidão de release

## Scan de vulnerabilidades e SBOM

- **Decisão**: Reaproveitar a evidência existente. `tools/scripts/validate-release-images.ps1` executa Trivy 0.72.0, fixado por digest, com `--ignore-unfixed --severity HIGH,CRITICAL --exit-code 1` e gera SBOM CycloneDX por imagem. O CI publica o artifact `image-security`; `publish.yml` repete o processo nos digests publicados (`release-image-security`).
- **Justificativa**: O gate já é bloqueante. A avaliação anterior o marcou como ausente porque procurou só nos workflows.
- **Alternativas consideradas**: Adicionar Grype, rejeitado por duplicar o scanner sem ganho.

## E2E com API simulada no CI

- **Decisão**: Novo job `e2e-mocked` em `ci.yml`. Ele roda Angular (`ng serve`) e nginx (`deploy/e2e/nginx-mocked.conf`) numa rede Docker isolada e o runner Playwright aponta para `http://altivy-mocked-proxy:8080`. O resultado entra em `Result`.
- **Justificativa**: Segue a topologia obrigatória (navegador só pela borda nginx) e reutiliza as imagens e a suíte documentadas em `frontend/tests/e2e/README.md`.
- **Alternativas consideradas**: Servir o build de produção estático pelo nginx, rejeitado porque exigiria um segundo arquivo nginx e divergiria do procedimento local documentado.

## Gatilho da reconstrução da projeção

- **Decisão**: Comando one-shot do worker: `dotnet Nodra.Notes.Worker.dll rebuild-projection <vaultId>`, executado com `compose run --rm worker` ou `exec`. O host é construído sem `RunAsync`, então os serviços em background não iniciam.
- **Justificativa**: O worker já tem montagem do vault e conexão com o PostgreSQL; não cria endpoint HTTP nem política de autorização nova (o Keycloak continua sendo a autoridade para usuários e a operação é de infraestrutura).
- **Alternativas consideradas**: Endpoint administrativo na API, rejeitado por exigir um novo escopo de autorização no Keycloak. Script SQL, rejeitado porque a projeção depende do parser Markdown.

## Remoção de projeções obsoletas sob concorrência

- **Decisão**: Listar o disco, fazer upsert, listar os caminhos projetados e, para cada caminho ausente da listagem, reconfirmar com `INoteStore.FindAsync` antes de `DeleteAsync`.
- **Justificativa**: Evita apagar a projeção de uma nota criada depois da listagem inicial e indexada pelo `NoteIndexBackgroundService`.
- **Alternativas consideradas**: Lock exclusivo do vault, rejeitado por bloquear gravações dos usuários.

## Vault indisponível

- **Decisão**: Se o diretório do vault não existir (`IVaultFileSystemProvisioner.ExistsAsync`), o comando falha com código de saída diferente de zero e não toca na projeção.
- **Justificativa**: Uma listagem vazia de um vault desmontado removeria todas as projeções.

## Hook de deploy

- **Decisão**: `deploy/hooks/nodra-deploy-hook.sh`, derivado de `altivy-it/dokpod:deploy/hooks/compose-deploy-hook.sh`, que lê `~/.config/nodra-deploy/deploy.env`. O `apply` faz: validar o manifesto, criar o backup (`nodra-ops.sh`), rodar o serviço de migrations pelo digest e subir os serviços pelo digest. O `check` valida a versão em execução.
- **Justificativa**: Contrato definido em `.github/workflows/deploy.yml` e em `docs/runbooks/deploy-projeto.md`.
- **Alternativas consideradas**: Reutilizar o hook do Dokpod, rejeitado porque ele não roda migrations e mapeia só as imagens do Dokpod.
