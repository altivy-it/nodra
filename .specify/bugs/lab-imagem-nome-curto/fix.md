# Correção de Bug: laboratório falha no Podman por imagem com nome curto

- **Slug**: lab-imagem-nome-curto
- **Corrigido em**: 2026-12-11
- **Avaliação**: ./assessment.md
- **Estado**: applied

## Resumo

Todas as referências `lzocateli/<imagem>:<tag>` em `tools/scripts/` e `deploy/`
passam a usar o nome totalmente qualificado `docker.io/lzocateli/...`.

## Alterações

| Arquivo | Alteração | Notas |
|------|--------|-------|
| `tools/scripts/start-self-hosted.ps1` | modificado | 5 imagens auxiliares qualificadas. |
| `tools/scripts/new-local-production-certificates.ps1` | modificado | Imagem do SDK qualificada (ajuda e execução). |
| `tools/scripts/build-brand-assets.ps1` | modificado | Imagem node qualificada. |
| `tools/scripts/install-gitleaks-hook.ps1` | modificado | Ajuda com a imagem qualificada. |
| `tools/scripts/test-keycloak-revocation.ps1` | modificado | Padrão de `-PlaywrightImage` qualificado. |
| `deploy/e2e/docker-compose-nodra.yaml` | modificado | `image:` qualificadas. |
| `deploy/self-hosted/compose.e2e.yaml` | modificado | Idem. |
| `deploy/self-hosted/configuration.yaml` | modificado | Idem. |

## Testes Adicionados ou Atualizados

- Nenhum teste novo; a execução completa do laboratório cobre o caminho.

## Verificação Local

- `--help` dos cinco scripts alterados: aprovado.
- `tools/scripts/start-local-lab.ps1 -RunE2E` (Podman rootless): laboratório pronto em `https://localhost:7443/nodra`; `tests/e2e/test_bff_session.py` 12/12 pelo nginx.
- Aliases `nodra-web`/`nodra-bff` em `identity-global`; `/nodra/` 200 e `/notes/` 301 para `/nodra/`.

## Desvios da Avaliação

Nenhum.

## Acompanhamento

- A imagem auxiliar `dotnet-aspnet:10.0.11-noble` é antiga; pode ser alinhada à base `10.0.16-noble-v1` numa manutenção futura.
