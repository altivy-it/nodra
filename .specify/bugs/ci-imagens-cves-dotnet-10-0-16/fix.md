# Correção de Bug: CVEs HIGH na base .NET 10.0.15 reprovam o gate de imagens

- **Slug**: ci-imagens-cves-dotnet-10-0-16
- **Corrigido em**: 2026-12-11
- **Avaliação**: ./assessment.md
- **Estado**: applied

## Resumo

As quatro imagens .NET passam a usar a base `lzocateli/dotnet-aspnet:10.0.16-noble-v1`
(runtimes 10.0.16, `libc6 2.39-0ubuntu8.13`) e o bundle de migrations usa o SDK
`10.0.405`. A imagem web, que também falhava no scan, passou para nginx
`1.30.9-trixie` com os pacotes Debian corrigidos fixados.

## Alterações

| Arquivo | Alteração | Notas |
|------|--------|-------|
| `backend/apps/api/Dockerfile` | modificado | Base de runtime 10.0.16 por digest de índice. |
| `backend/apps/bff/Dockerfile` | modificado | Idem. |
| `backend/apps/worker/Dockerfile` | modificado | Idem. |
| `deploy/production/migrations.Dockerfile` | modificado | SDK `10.0.405-noble` e base de runtime 10.0.16, ambos por digest. |
| `frontend/web/Dockerfile` | modificado | nginx `1.30.9-trixie` por digest; fixa `libc6`/`libc-bin` `2.41-12+deb13u6` e `libzstd1` `1.5.7+dfsg-1+deb13u1`. |
| `docs/ci-cd-seguranca.md` | documentação | Versões, receita da base (`1d262bad…`) e licenças das novas bases. |

## Testes Adicionados ou Atualizados

- Nenhum teste novo; o gate existente de `validate-release-images.ps1` (Trivy
  0.72.0, `HIGH,CRITICAL`, `--ignore-unfixed`) cobre a regressão sem dispensas.

## Verificação Local

- `podman build --format docker` das cinco imagens e Trivy 0.72.0 (mesmo digest
  e mesmos parâmetros do gate) sobre os archives: `api`, `bff`, `worker`,
  `migrations` e `web` com código 0, sem achados `HIGH,CRITICAL` corrigíveis.
- API: runtime `10.0.16` e `libc6 2.39-0ubuntu8.13` na imagem final.
- Web: `/` e fallback da SPA (`/vault/x`) responderam 200; processo como `nginx`.
- `tools/scripts/test-self-hosted-upgrade.ps1` com o bundle novo
  (`localhost/nodra-migrations:scan`) e a API nova por digest, sobre o PostgreSQL
  e o gateway compartilhados: 12→13 migrations, schema e fixture preservados,
  liveness pelo gateway.

## Desvios da Avaliação

- Escopo ampliado para `frontend/web/Dockerfile`: a avaliação previa apenas
  confirmar o scan da web, mas ela também tinha achados `HIGH` corrigíveis
  (glibc CVE-2026-136270, OpenSSL CVE-2026-107494 e CVE-2026-124709, zstd
  CVE-2026-124851). O nginx 1.30.9 trouxe o OpenSSL corrigido; glibc e zstd
  corrigidos ainda não estavam na imagem base e foram fixados por apt, no mesmo
  padrão já usado para `zlib1g` e Kerberos.

## Acompanhamento

- Confirmar build, scan e atestações no CI real (Docker BuildKit).
- Quando a imagem oficial do nginx incorporar glibc `deb13u6` e zstd `deb13u1`,
  remover as fixações correspondentes.
- O link da receita oficial do nginx em `docs/ci-cd-seguranca.md` ainda aponta
  para o commit da 1.30.7; a licença (BSD-2-Clause) não mudou.
