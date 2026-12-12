# Contrato: hook de deploy do Nodra

Chamado por `.github/workflows/deploy.yml` via SSH:

```text
$DEPLOY_HOOK apply <manifesto> <arquivo-token> <ator>
$DEPLOY_HOOK check <manifesto> <versão>
```

- O caminho do hook deve casar com `^/[a-zA-Z0-9/_.-]+$`; no ambiente `quality`, é `/home/brazildevops/nodra-deploy/nodra-deploy-hook.sh`.
- Configuração: `~/.config/nodra-deploy/deploy.env` (diretório do Compose, arquivo Compose, arquivo de ambiente, projeto e ordem de serviços). Sem secrets no repositório.
- `apply`:
  1. rejeitar manifesto inválido ou imagem fora de `ghcr.io/altivy-it/nodra-*@sha256:`;
  2. criar o backup antes de qualquer alteração;
  3. executar `nodra-migrations` pelo digest;
  4. subir `api`, `bff`, `worker` e `web` pelos digests;
  5. aguardar o health check pela borda.
- `check`: confirma que os containers em execução usam os digests do manifesto e respondem ao health check.
- Falhas retornam código diferente de zero e não imprimem secrets nem o token.
