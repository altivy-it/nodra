# Baseline de desempenho de notas

Primeiro baseline medido para o gate G10 de
[prontidão de release](../prontidao-release.md). As metas vêm do
[plano mestre](../plano-mestre.md) (§9.1): abrir uma nota em até 500 ms e
salvá-la em até 750 ms, ambos no p95.

## Resultado

Medição de 2026-11-24 no laboratório Podman local. As duas metas foram
atendidas.

| Operação | Amostras | p50 (ms) | p95 (ms) | p99 (ms) | Máximo (ms) | Meta p95 (ms) |
|---|---:|---:|---:|---:|---:|---:|
| Abrir nota (`GET` da nota) | 200 | 10,5 | 14,6 | 19,6 | 42,1 | 500 |
| Salvar nota (`PUT` com `If-Match`) | 200 | 18,8 | 26,6 | 40,9 | 365,7 | 750 |
| Listar catálogo do vault (`GET /notes`) | 50 | 56,5 | 77,8 | 93,9 | 106,4 | — |
| Listar pasta com 1.000 notas (`GET /entries`) | 50 | 321,1 | 369,9 | 455,1 | 473,5 | — |

A listagem não tem meta acordada. A listagem de uma pasta com 1.000 entradas
é a operação mais lenta e deve ser acompanhada nas próximas medições.

## Ambiente e método

- Stack do laboratório (`deploy/self-hosted/`) acessada pela borda do gateway
  nginx em `https://localhost:7443/nodra`, passando por BFF, API, PostgreSQL e
  filesystem reais.
- Vault sintético isolado `lab-write-e2e`, com 1.000 notas Markdown de cerca de
  2,5 KB na pasta `perf-baseline/`. O vault não contém dados reais.
- Um usuário autenticado pelo Keycloak; requisições sequenciais pelo
  `APIRequestContext` do Playwright, na mesma máquina da stack.
- 10 iterações de aquecimento descartadas; 200 amostras com notas escolhidas por
  seed fixa. A listagem é medida a cada quatro iterações.
- O tempo é medido no cliente e inclui TLS, proxy, BFF e a comunicação com o
  driver do Playwright. Por isso, o valor é conservador para a API.

Limites: a medição não cobre a renderização no navegador, concorrência entre
usuários nem hardware de produção. Repita o baseline na VM `quality` antes de
promover uma release.

## Como executar

O teste é opt-in e não faz parte das seleções `mocked` e `authenticated`. Os
comandos ficam em
[frontend/tests/e2e/README.md](../../frontend/tests/e2e/README.md#baseline-de-desempenho).
O teste grava o relatório JSON em `/app/reports/performance-baseline.json` e
falha se alguma meta de p95 for excedida.

## Ferramenta de carga

A [ADR 2026-0001](../adr/2026-0001-padronizacao-testes-carga-k6.md) padroniza o
k6, distribuído sob AGPLv3. Essa licença é copyleft e conflita com a regra do
projeto que só admite dependências permissivas. Por isso, este baseline usa o
harness Playwright/pytest já adotado (Apache-2.0). A ADR precisa de revisão
humana antes de qualquer uso do k6.
