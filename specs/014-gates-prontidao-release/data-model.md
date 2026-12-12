# Modelo de Dados: Gates de prontidão de release

## Gate de prontidão (documento `docs/prontidao-release.md`)

| Campo | Descrição | Regra |
|---|---|---|
| `id` | Identificador curto (`G01`…) | Único |
| `critério` | Texto da seção 14 do plano mestre ou do gate da Fase 1 | Obrigatório |
| `estado` | `PASS`, `FAIL`, `WAIVED` ou `NOT RUN` | Sem evidência, o estado é `NOT RUN` |
| `evidência` | Link de execução, artifact, comando ou relatório | Obrigatória para `PASS` |
| `data` | Data ISO da evidência | Obrigatória para `PASS` |
| `responsável` | Quem aceitou o waiver | Obrigatório para `WAIVED`, com prazo |

Transições: `NOT RUN → PASS|FAIL`, `FAIL → PASS|WAIVED`, `WAIVED → PASS`. Evidência expirada volta o gate a `NOT RUN`.

## Projeção de nota (`altivy.note_projections`, existente)

Chave `(vault_id, path)`. Campos derivados do arquivo: `content_hash`, `title`,
`properties_json`, `tags_json`, `headings_json`, `wiki_links_json`,
`markdown_links_json` e `indexed_at`. Sem mudança de schema.

Regras da reconstrução:

- toda nota do disco gera um upsert;
- uma projeção sem arquivo no disco é removida só depois da reconfirmação;
- um vault sem diretório aborta a operação sem alterar nada.
