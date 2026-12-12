# Avaliação de Bug: CVEs HIGH na base .NET 10.0.15 reprovam o gate de imagens

- **Slug**: ci-imagens-cves-dotnet-10-0-16
- **Criada em**: 2026-12-11
- **Origem**: texto colado (falha do job `Container Images`, run `48909868536`, PR #41)
- **Veredito**: valid
- **Severidade**: high

## Relato (literal ou resumido)

O job `Container Images` do PR #41 falha no gate Trivy de
`tools/scripts/validate-release-images.ps1`. O artifact `image-security` da
execução lista, para a imagem `api`, achados `HIGH` corrigíveis:

- `libc6`/`libc-bin` `2.39-0ubuntu8.9` → `2.39-0ubuntu8.13` (CVE-2026-136270);
- `Microsoft.NETCore.App.Runtime` e `Microsoft.AspNetCore.App.Runtime` `10.0.15`
  → `10.0.16` (CVE-2026-128145, CVE-2026-133284, CVE-2026-133285,
  CVE-2026-133289, CVE-2026-133290, CVE-2026-133298, CVE-2026-136568,
  CVE-2026-136570).

O script interrompe na primeira imagem reprovada; BFF, worker, migrations e web
não chegaram a ser escaneadas nessa execução.

## Sintoma

O CI reprova qualquer PR porque a base de runtime fixada por digest acumulou
CVEs publicadas depois de 2026-11-24 (último CI verde da `main`). O esperado é o
gate passar sem achados `HIGH,CRITICAL` corrigíveis.

## Reprodução

1. Executar o CI (job `Container Images`) em qualquer commit com as bases atuais.
2. `validate-release-images.ps1` constrói as imagens e roda Trivy 0.72.0 com
   `--ignore-unfixed --severity HIGH,CRITICAL --exit-code 1`.
3. O scan da `api` retorna código 1 com os achados acima.

## Caminhos de Código Suspeitos

- `backend/apps/api/Dockerfile:18` — runtime `lzocateli/dotnet-aspnet:10.0.15-noble-v1@sha256:de0e9e46…`.
- `backend/apps/bff/Dockerfile:15` — mesma base.
- `backend/apps/worker/Dockerfile:18` — mesma base.
- `deploy/production/migrations.Dockerfile:2` — SDK `10.0.404`, que embute o runtime pack `10.0.15` no bundle autossuficiente.
- `deploy/production/migrations.Dockerfile:24` — mesma base de runtime.
- `docs/ci-cd-seguranca.md:100` — documenta as versões das bases.

## Hipótese de Causa Raiz

Não há regressão de código: novas CVEs foram publicadas para glibc do Ubuntu
24.04 e para o runtime .NET 10.0.15 após a última atualização das bases
(bug `ci-imagens-vulneraveis`, 2026-11-18). O gate funciona como previsto.
Confiança: high.

## Correção Proposta

**Preferencial**: atualizar a base de runtime para
`docker.io/lzocateli/dotnet-aspnet:10.0.16-noble-v1@sha256:3c3c0720d57274e329e414e7c71c236f6a5ec67b8b24bc6c98294d55ba935e8a`
(verificada localmente: `libc6 2.39-0ubuntu8.13`, runtimes `10.0.16`) nas quatro
imagens .NET, e o SDK do bundle para
`mcr.microsoft.com/dotnet/sdk:10.0.405-noble@sha256:aff8e56307cc2389d1b07d60a2d9512402361d445be6e24630e1edf89ae50bcd`
(runtimes `10.0.16`), compatível com `global.json` (`10.0.400`, `latestPatch`).
Escanear localmente as cinco imagens para confirmar que a web também passa.

**Alternativas**:
- Waiver temporário das CVEs: rejeitado; há correção disponível e o gate G13 exige ausência de vulnerabilidade crítica conhecida.

**Arquivos Prováveis de Alteração**:
- `backend/apps/api/Dockerfile`
- `backend/apps/bff/Dockerfile`
- `backend/apps/worker/Dockerfile`
- `deploy/production/migrations.Dockerfile`
- `docs/ci-cd-seguranca.md`

**Testes a Adicionar ou Atualizar**:
- Nenhum teste novo; o gate existente de `validate-release-images.ps1` cobre a regressão. Validar build e scan Trivy local das cinco imagens e o bundle de migrations contra PostgreSQL real.

## Riscos e Considerações

- Atualização de patch do runtime .NET (10.0.15 → 10.0.16): baixo risco de compatibilidade.
- A imagem `lzocateli/dotnet-aspnet` é mantida pelo mantenedor; a licença da receita (MIT) é a mesma da versão anterior.
- O SDK `lzocateli/dotnet-sdk:10.0.400-noble` dos estágios de build de API/BFF/worker não vai para a imagem final; fica fora do escopo.

## Perguntas em Aberto

- Nenhuma.
