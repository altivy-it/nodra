# Deploy do Nodra

Semente do Altivy.Groundwork (componente `deploy`): este arquivo pertence ao projeto e
complementa o procedimento padrão de [deploy-e-rollback.md](deploy-e-rollback.md).
Contrato do Nodra aceito no ADR 0009. Configuração e homologação reais continuam
pendentes; nenhum deploy foi executado nesta implementação.

## Destinos

| Environment | Destino | Runner | Revisores |
| --- | --- | --- | --- |
| `quality` | Host Nodra a configurar pelo operador | GitHub-hosted com SSH | Administração da Altivy, equipe validada |
| `production` | Host Nodra a configurar pelo operador | GitHub-hosted com SSH | Administração da Altivy, equipe validada |

## Execução

O operador aciona gw-deploy.yml somente na tag de uma release publicada. O guard
canônico valida origem, manifesto, atestação e ambiente. deploy.yml recebe esse
artifact, valida o destino/hook e usa SSH com BatchMode e host key obrigatória.
O workflow envia manifesto e token efêmero por stdin para um diretório remoto
restrito, chama `DEPLOY_HOOK apply` e remove o diretório e a chave temporária.
Nenhuma imagem ou digest livre é aceito como entrada do workflow.

O hook versionado é
[`deploy/hooks/nodra-deploy-hook.sh`](../../deploy/hooks/nodra-deploy-hook.sh)
(contrato em `specs/014-gates-prontidao-release/contracts/nodra-deploy-hook.md`).
Ele foi homologado no laboratório Podman, mas **ainda não está instalado** em
`quality` nem em `production`. Comandos:

- `apply <manifesto> <arquivo-token> <actor>`: exige exatamente as cinco imagens
	`ghcr.io/altivy-it/nodra-*` com digest `sha256` e `repository`
	`altivy-it/nodra`. Recusa qualquer outra entrada com código 3, sem tocar no
	host. Faz login com authfile temporário e pull por digest. Se nenhuma imagem
	mudou, encerra sem parar, migrar ou recriar nada. Caso contrário:
	1. valida o Compose com o override `compose-release.yaml` gerado (código 1);
	2. para `bff`, `api` e `worker` e cria o backup coordenado no formato de
		`start-self-hosted.ps1` (dump, tar de `vaults/` e `bff-keys/`, metadata e
		checksums). Se não conseguir parar ou copiar, retoma os writers e sai com
		código 4;
	3. executa `nodra-migrations` pelo digest; em caso de falha, retoma os
		writers e sai com código 5;
	4. recria os serviços desatualizados e aguarda containers saudáveis e
		`HEALTH_URL` com `"authenticated":false` (código 6).
- `check <manifesto> <versão>`: confere versão do manifesto, label
	`org.opencontainers.image.version`, ID da imagem em execução, estado dos
	containers e a borda nginx. Divergências saem com código 7.

### Instalar em um host Podman

1. Copie o script para o caminho de `DEPLOY_HOOK` (em `quality`:
	`/home/brazildevops/nodra-deploy/nodra-deploy-hook.sh`) com modo `0755`, sem
	permissão de escrita para outros usuários.
2. Crie `~/.config/nodra-deploy/deploy.env` com modo `0600`, usando as chaves
	de `nodra-deploy-hook.sh --help`: diretório e arquivos do Compose,
	env-files, projeto, rede/env-file de migrations (com
	`ALTIVY_DESIGNTIME_CONNECTION_STRING`), container PostgreSQL, `DATA_ROOT` e
	`HEALTH_URL` público (`https://<host>/nodra/bff/session`). Env-files com
	secrets ficam fora do repositório, com modo `0600`.
3. Execute `nodra-deploy-hook.sh --help` e um `check` com o manifesto da versão
	em execução antes do primeiro `apply` real.

Evidência de laboratório (2026-11-24, registry local espelhando
`ghcr.io/altivy-it`):
- seis manifestos inválidos foram recusados com código 3;
- a configuração incompleta foi recusada com código 1, sem parar serviços;
- o `apply` recriou somente o serviço ausente, depois de backup e migrations;
- o `check` foi aprovado nos quatro serviços e na borda;
- a reaplicação foi idempotente;
- `test-self-hosted-recovery.ps1` restaurou o backup gerado pelo hook (5 vaults).

`tools/scripts/convert-release-manifest.ps1` produz apenas as cinco referências
OCI permitidas em `images.env`. Não verifica criptograficamente a atestação e
nunca substitui o guard de origem. O destino deve ser novo; não sobrescreve
configuração existente. O hook não depende dele: lê o manifesto JSON diretamente.
Instale o hook em cada environment somente após revisão do operador.

Secrets por Environment: DEPLOY_SSH_KEY e DEPLOY_SSH_KNOWN_HOSTS. Variáveis:
DEPLOY_SSH_TARGET e DEPLOY_HOOK. Não enviar valores por chat nem armazená-los
no repositório. Ver [configuração GitHub](../ci-cd-seguranca.md).

## Migrações e compatibilidade

Esta feature não altera SQL, schema, vaults, realm ou key ring. O namespace novo
é ghcr.io/altivy-it/nodra-*; imagens já instaladas não são movidas ou substituídas
automaticamente. rollbackMinimumVersion permanece 0.0.0; uma mudança contract
futura exige revisão e atualização explícita desse limite.

## Smoke test e verificações após o deploy

O job smoke usa o mesmo Environment protegido e chama o hook check com o
manifesto validado e a versão esperada. Ele não comprova login/logout OIDC,
upgrade ou recuperação se o hook/laboratório não tiver sido qualificado.
T025/T031 da feature 010 e os gates remotos da feature 011 permanecem rastreados.

## Contatos

Administração da Altivy. Autoria das contribuições desta manutenção:
lunadev00 <luna@altivy.it>. Não usar uma conta pessoal como fallback de aprovador.
