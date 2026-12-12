# Contrato: comando `rebuild-projection`

```text
dotnet Nodra.Notes.Worker.dll rebuild-projection <vaultId>
```

Executado dentro do container do worker, com a mesma configuração do serviço
(`ConnectionStrings__AltivyPostgres` e `VaultStorage__Root`).

| Situação | Saída padrão | Código de saída |
|---|---|---|
| Sucesso | `Projeção reconstruída: vault=<id> notas=<n> removidas=<m>` | `0` |
| Argumentos inválidos (sem vault, extra ou `vaultId` fora da regra de domínio: 1–64 caracteres `a-z`, `0-9` ou `-`) | uso em stderr | `2` |
| Vault sem diretório no disco | erro em stderr; projeção inalterada | `3` |
| Falha inesperada | erro em stderr, sem conteúdo de nota | `1` |

Sem argumento `rebuild-projection`, o worker mantém o comportamento atual de serviço em background.

Exemplo (Compose de produção ou laboratório):

```bash
podman compose run --rm --no-deps worker rebuild-projection lab-0001
```
