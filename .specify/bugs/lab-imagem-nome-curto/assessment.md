# Avaliação de Bug: laboratório falha no Podman por imagem com nome curto

- **Slug**: lab-imagem-nome-curto
- **Criada em**: 2026-12-11
- **Origem**: texto colado (falha de `tools/scripts/start-local-lab.ps1 -Build -RunE2E` na `main` 6b20134)
- **Veredito**: valid
- **Severidade**: high

## Relato (literal ou resumido)

`start-local-lab.ps1` falha após o preflight com `Etapa Docker falhou (exit 125)`
em `tools/scripts/start-self-hosted.ps1`. Reproduzindo a etapa:
`Error: short-name resolution enforced but cannot prompt without a TTY`.

## Sintoma

O Nodra não sobe no laboratório Podman quando a imagem auxiliar
`lzocateli/dotnet-aspnet:10.0.11-noble` não está no cache local. O esperado é o
laboratório baixar a imagem e subir.

## Reprodução

1. Remover a imagem auxiliar do cache local (ou usar um host novo).
2. Executar `tools/scripts/start-local-lab.ps1`.
3. A etapa `podman run ... lzocateli/dotnet-aspnet:10.0.11-noble` termina com código 125.

## Caminhos de Código Suspeitos

- `tools/scripts/start-self-hosted.ps1:284,318,336,348` — imagens auxiliares por nome curto.
- `deploy/e2e/docker-compose-nodra.yaml`, `deploy/self-hosted/compose.e2e.yaml`, `deploy/self-hosted/configuration.yaml` — `image:` por nome curto.
- `tools/scripts/new-local-production-certificates.ps1`, `build-brand-assets.ps1`, `install-gitleaks-hook.ps1`, `test-keycloak-revocation.ps1` — mesmas referências curtas.

## Hipótese de Causa Raiz

O Podman rootless aplica `short-name-mode = enforcing` e, sem TTY, recusa
resolver nomes sem registry. Funcionava enquanto a imagem estava em cache.
Confiança: high.

## Correção Proposta

**Preferencial**: qualificar com `docker.io/` todas as referências `lzocateli/<imagem>:<tag>` em `tools/scripts/` e `deploy/`.

**Arquivos Prováveis de Alteração**: os arquivos listados acima.

**Testes a Adicionar ou Atualizar**: `--help` dos scripts alterados e execução completa de `start-local-lab.ps1 -RunE2E`.

## Riscos e Considerações

- Nenhum para Docker, que já resolve `lzocateli/...` em `docker.io`.

## Perguntas em Aberto

- Nenhuma.
