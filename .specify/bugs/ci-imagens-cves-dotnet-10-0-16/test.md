# Verificação de Bug: CVEs HIGH na base .NET 10.0.15 reprovam o gate de imagens

- **Slug**: ci-imagens-cves-dotnet-10-0-16
- **Verificado em**: 2026-12-11
- **Avaliação**: ./assessment.md
- **Correção**: ./fix.md
- **Resultado**: resolved locally; CI pendente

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
| Job `Container Images` no CI do PR #41 | pendente da nova execução |

## Conclusão

Resolvido localmente. A confirmação definitiva é o job `Container Images` e o
check `Result` do PR #41 passarem com Docker BuildKit.
