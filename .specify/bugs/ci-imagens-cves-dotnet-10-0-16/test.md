# Verificação de Bug: CVEs HIGH na base .NET 10.0.15 reprovam o gate de imagens

- **Slug**: ci-imagens-cves-dotnet-10-0-16
- **Verificado em**: 2026-12-11
- **Avaliação**: ./assessment.md
- **Correção**: ./fix.md
- **Resultado**: resolved

## Critério

O gate Trivy de `validate-release-images.ps1` não encontra achados
`HIGH,CRITICAL` corrigíveis nas cinco imagens, sem waivers, e as imagens
continuam funcionais.

## Evidências

| Verificação | Resultado |
|---|---|
| Trivy 0.72.0 local nas cinco imagens (parâmetros do gate) | aprovado, código 0 em todas |
| Runtime e glibc da imagem API | `10.0.16`, `libc6 2.39-0ubuntu8.13` |
| Smoke da web (`/` e fallback da SPA) | 200, usuário `nginx` |
| Bundle de migrations e API novos no ensaio de upgrade sobre a infra compartilhada | aprovado (12→13, liveness pelo gateway) |
| Job `Container Images` e check `Result` no CI do PR #41 (`a9efdbf`, [run 48912312294](https://github.com/altivy-it/nodra/actions/runs/48912312294)) | aprovado |

## Conclusão

Resolvido. O job `Container Images` (Docker BuildKit, build, scan e atestações)
e o check `Result` do PR #41 passaram em `a9efdbf`.
