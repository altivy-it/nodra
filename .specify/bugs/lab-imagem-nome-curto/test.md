# Verificação de Bug: laboratório falha no Podman por imagem com nome curto

- **Slug**: lab-imagem-nome-curto
- **Verificado em**: 2026-12-11
- **Avaliação**: ./assessment.md
- **Correção**: ./fix.md
- **Resultado**: resolved

## Evidências

| Verificação | Resultado |
|---|---|
| Etapa original (`podman run` da imagem auxiliar sem cache) | falhava com 125; passa com o nome qualificado |
| `start-local-lab.ps1 -RunE2E` completo | aprovado; 12/12 E2E reais pelo nginx |
| Referências curtas `lzocateli/...:tag` restantes em `tools/scripts` e `deploy` (código) | nenhuma |
