# Especificação da Funcionalidade: Gates de prontidão de release

**Branch da Funcionalidade**: `014-gates-prontidao-release`

**Criada em**: 2026-11-24

**Status**: Em implementação — T001–T018, T020 e T022–T026 concluídas; T019 e T021 aguardam ação do operador no ambiente `quality` (G12)

**Entrada**: Descrição fornecida: "Use a speckit e ataque a lista de gates, da mais facil para mais dificil", referente à matriz de prontidão de release levantada em 2026-11-24 contra a seção 14 do plano mestre e o gate de saída da Fase 1.

> Redija esta especificação em português brasileiro (pt-BR). Preserve identificadores, nomes de API, comandos e termos técnicos necessários.

## Contexto

A avaliação de prontidão de 2026-11-24 classificou o Nodra como **NO-GO** para a
primeira versão estável. Esta feature fecha os gates operacionais e de
qualidade, em ordem crescente de esforço. Ficam fora dela as funcionalidades de
produto ainda em rascunho (busca, wiki links, anexos, autosave e command
palette), cobertas pelas specs 001–008, que aguardam revisão humana.

Cada história corresponde a um gate da matriz e pode ser entregue e demonstrada
isoladamente. A prioridade reflete o esforço (P1 = mais fácil), por decisão
explícita do solicitante.

## Cenários de Usuário e Testes *(obrigatório)*

### História de Usuário 1 - Evidência consolidada de supply chain (Prioridade: P1)

Como responsável pela release, quero uma matriz de gates versionada que registre
o estado (`PASS`, `FAIL`, `WAIVED`, `NOT RUN`) e a evidência verificável de cada
critério de prontidão. O ponto de partida são o scan de vulnerabilidades e o
SBOM das imagens, que o CI já produz.

**Motivo da prioridade**: Não exige mudança de produto. Corrige uma
classificação equivocada (scan e SBOM foram marcados como ausentes) e serve de
base de acompanhamento para as demais histórias.

**Teste independente**: Abrir a matriz e seguir a evidência de scan e SBOM até
a execução de CI correspondente.

**Cenários de aceitação**:

1. **Dado** um commit da `main` com CI verde, **Quando** o responsável consulta a matriz, **Então** encontra o scan e o SBOM das cinco imagens classificados, com a execução e o artefato de evidência.
2. **Dado** um gate sem evidência, **Quando** a matriz é consultada, **Então** ele aparece como `NOT RUN`, nunca como `PASS`.

---

### História de Usuário 2 - Fluxos de interface verificados a cada mudança (Prioridade: P2)

Como mantenedor, quero que os cenários de interface com API simulada rodem em
todo pull request, acessando a aplicação somente pela borda do proxy, para que
regressões visíveis ao usuário bloqueiem o merge.

**Motivo da prioridade**: A suíte e a topologia já existem; falta torná-las
obrigatórias.

**Teste independente**: Abrir um pull request e observar o check de interface
executar os cenários simulados e publicar o relatório.

**Cenários de aceitação**:

1. **Dado** um pull request, **Quando** o CI executa, **Então** os cenários simulados rodam contra o proxy e o resultado entra no check agregado.
2. **Dado** um cenário simulado quebrado, **Quando** o CI executa, **Então** o check falha e o relatório fica disponível para diagnóstico.

---

### História de Usuário 3 - Índice reconstruível a partir do vault (Prioridade: P3)

Como operador, quero reconstruir integralmente a projeção de notas de um vault a
partir dos arquivos Markdown, removendo as entradas que não existem mais no
disco. Assim recupero o índice após corrupção, restauração ou alteração externa.

**Motivo da prioridade**: A lógica de projeção já existe, mas não tem gatilho
operacional, não remove entradas obsoletas e não tem teste com banco real.

**Teste independente**: Em banco real, apagar e corromper projeções, executar a
reconstrução e comparar o resultado com o conteúdo do vault.

**Cenários de aceitação**:

1. **Dado** um vault com notas e uma projeção vazia, **Quando** o operador executa a reconstrução, **Então** a projeção passa a conter exatamente as notas do disco.
2. **Dado** uma projeção com entradas de notas removidas do disco, **Quando** a reconstrução roda, **Então** essas entradas são removidas e as demais preservadas.
3. **Dado** o vault de exemplo somente leitura, **Quando** a reconstrução roda, **Então** nenhum arquivo do vault é alterado.

---

### História de Usuário 4 - Backup e restauração comprovados em ambiente limpo (Prioridade: P4)

Como operador, quero executar backup e restauração em um ambiente sem estado
prévio e registrar a evidência, para confiar no procedimento de recuperação.

**Motivo da prioridade**: Scripts e runbooks existem; falta uma execução
registrada no laboratório local.

**Teste independente**: Criar um snapshot do laboratório, restaurá-lo em
container efêmero e conferir as contagens agregadas e os privilégios.

**Cenários de aceitação**:

1. **Dado** um laboratório com dados sintéticos, **Quando** o backup e a restauração são executados, **Então** as contagens agregadas coincidem e nenhum conteúdo de nota é exibido.

---

### História de Usuário 5 - Autenticação, encerramento de sessão e revogação comprovados (Prioridade: P5)

Como responsável de segurança, quero evidência de login, logout e revogação de
acesso pelo provedor de identidade no laboratório, para provar que a aplicação
falha fechada.

**Motivo da prioridade**: Os scripts existem, mas dependem do laboratório de
identidade em execução.

**Teste independente**: Executar o cenário de revogação no laboratório e
verificar a negação após remover a associação e o acesso após restaurá-la.

**Cenários de aceitação**:

1. **Dado** um usuário autorizado, **Quando** sua associação é removida no provedor de identidade, **Então** o acesso ao vault é negado e a associação é restaurada ao final.
2. **Dado** uma sessão ativa, **Quando** o usuário a encerra, **Então** as chamadas protegidas passam a ser recusadas.

---

### História de Usuário 6 - Candidata validada em homologação (Prioridade: P6)

Como responsável pela release, quero instalar uma candidata no ambiente
`quality` da VM compartilhada, por um hook dedicado ao Nodra que faça backup,
migrations e verificação. Isso libera o gate de preview da versão `0.2.0`.

**Motivo da prioridade**: Depende de secrets cadastrados pelo operador e de
acesso à VM.

**Teste independente**: Executar `apply` e `check` do hook no laboratório, com
manifesto sintético, e depois no ambiente `quality`.

**Cenários de aceitação**:

1. **Dado** um manifesto válido, **Quando** o hook executa `apply`, **Então** faz backup, aplica as migrations e sobe os serviços pelos digests do manifesto.
2. **Dado** um manifesto com imagem fora do namespace institucional, **Quando** o hook executa, **Então** recusa sem alterar o ambiente.

---

### História de Usuário 7 - Baseline de desempenho (Prioridade: P7)

Como mantenedor, quero medir abertura, salvamento e listagem em vaults de
referência e registrar um baseline comparável entre versões.

**Motivo da prioridade**: Exige dados sintéticos de volume e ambiente estável;
é o gate de maior esforço nesta feature.

**Teste independente**: Executar o benchmark contra o laboratório e comparar com
as metas do plano mestre.

**Cenários de aceitação**:

1. **Dado** um vault de referência, **Quando** o benchmark roda, **Então** os percentis de abertura e salvamento são registrados e comparados às metas.

### História de Usuário 8 - Testes e roteamento sobre a infraestrutura compartilhada (Prioridade: P8)

Como operador, quero que todo teste e toda rota do Nodra usem o PostgreSQL e o
gateway nginx compartilhados do `architecture-knowledge-base`, com o nome Nodra
nos aliases e no prefixo público, para não manter infraestrutura duplicada.

**Por que esta prioridade**: acréscimo de 2026-12-11. O ensaio de upgrade
(`deploy/e2e/compose-upgrade-test.yaml`) definia PostgreSQL e nginx próprios,
contrariando a regra de que infraestrutura compartilhada vem do
`architecture-knowledge-base`.

**Teste Independente**: executar `tools/scripts/test-self-hosted-upgrade.ps1`
com a plataforma `altivy-identity` em execução e confirmar o smoke pelo gateway
compartilhado e o teardown sem resíduos.

**Cenários de Aceitação**:

1. **Dado** a plataforma compartilhada em execução, **Quando** o ensaio de upgrade roda, **Então** o database e o role efêmeros são criados no PostgreSQL compartilhado, o smoke passa pelo gateway compartilhado e o teardown remove database, role e containers.
2. **Dado** a plataforma parada ou o gateway sem as rotas do Nodra, **Quando** o ensaio é iniciado, **Então** ele falha antes de criar qualquer recurso, com mensagem acionável.
3. **Dado** uma requisição a `/notes/...`, **Quando** chega ao gateway, **Então** recebe `301` para `/nodra/...` preservando caminho e query.

### Casos de Borda

- Um gate cuja evidência expirou (artefato de CI removido por retenção) volta a `NOT RUN`.
- A reconstrução durante uma gravação concorrente não pode apagar a projeção de uma nota recém-criada.
- Com o vault indisponível ou degradado, a reconstrução falha com erro claro, sem apagar a projeção existente.
- Com o laboratório de identidade parado, as histórias 4 e 5 ficam `NOT RUN`, sem simular sucesso.
- Sem os secrets de `quality`, a história 6 fica bloqueada e nenhum deploy é tentado.

## Requisitos *(obrigatório)*

### Requisitos Funcionais

- **FR-001**: A feature DEVE manter uma matriz de gates versionada, com estado e evidência para cada critério de prontidão da seção 14 do plano mestre e do gate de saída da Fase 1.
- **FR-002**: Gates sem evidência DEVEM aparecer como `NOT RUN`; waivers DEVEM registrar responsável, motivo e prazo.
- **FR-003**: O CI DEVE executar os cenários de interface com API simulada em todo pull request, somente pela borda do proxy em container, e incluir o resultado no check agregado.
- **FR-004**: O sistema DEVE oferecer ao operador um gatilho para reconstruir a projeção de notas de um vault a partir do disco.
- **FR-005**: A reconstrução DEVE remover as projeções de notas inexistentes no disco e NÃO DEVE alterar arquivos do vault.
- **FR-006**: A reconstrução DEVE ter teste de integração com PostgreSQL real.
- **FR-007**: Backup, restauração e revogação DEVEM ter evidência registrada sem expor conteúdo de notas nem secrets.
- **FR-008**: O hook de deploy do Nodra DEVE seguir o contrato `apply`/`check` do workflow de deploy, recusar imagens fora do namespace institucional e executar backup e migrations antes de subir os serviços.
- **FR-009**: O baseline de desempenho DEVE registrar percentis de abertura, salvamento e listagem para comparação entre versões.
- **FR-010**: Composes e testes do Nodra NÃO DEVEM definir PostgreSQL, nginx ou Keycloak próprios; DEVEM usar a plataforma `altivy-identity` do `architecture-knowledge-base` (redes `identity-client` e `identity-global`).
- **FR-011**: As rotas do Nodra no gateway compartilhado DEVEM ter fonte de verdade em `deploy/nginx.nodra.locations`, publicada como `conf.d/nodra.locations` no `architecture-knowledge-base`.
- **FR-012**: Os aliases do Nodra em `identity-global` DEVEM ser `nodra-web` e `nodra-bff`, e o prefixo público local DEVE ser `/nodra`, com `301` a partir de `/notes`; realm, clients, banco, roles e tema `altivy` permanecem preservados (contrato da spec 010).

### Entidades Principais

- **Gate de prontidão**: critério, estado, evidência (link ou comando), data, responsável e eventual waiver.
- **Projeção de nota**: metadados reconstruíveis de uma nota, derivados exclusivamente do arquivo no vault.

## Critérios de Sucesso *(obrigatório)*

### Resultados Mensuráveis

- **SC-001**: 100% dos critérios de prontidão da seção 14 aparecem na matriz com estado e evidência, ou como `NOT RUN`.
- **SC-002**: Todo pull request executa os cenários de interface, e um cenário quebrado impede o merge.
- **SC-003**: Depois de apagar e corromper a projeção, a reconstrução restaura 100% das notas do vault e remove 100% das entradas obsoletas.
- **SC-004**: Backup e restauração em ambiente limpo concluem com contagens agregadas idênticas.
- **SC-005**: Ao final da feature, nenhum gate desta feature permanece `FAIL` sem waiver formal.
- **SC-006**: Nenhum arquivo Compose do Nodra declara serviço PostgreSQL, nginx ou Keycloak, e o ensaio de upgrade conclui sem deixar database, role ou container efêmero.

## Esclarecimentos

### Sessão 2026-12-11

- P: O ensaio de upgrade pode manter PostgreSQL e nginx próprios? → R: Não; use o PostgreSQL e o gateway compartilhados (decisão do mantenedor).
- P: Até onde vai a renomeação para Nodra na infraestrutura compartilhada? → R: Nomes, documentação, manifesto, prefixo `/nodra` e aliases de rede `nodra-web`/`nodra-bff`; realm, clients, banco, roles e tema `altivy` ficam preservados (decisão do mantenedor). Os aliases `altivynotes-*` da borda de produção VPS ficam fora deste acréscimo.
- P: Como publicar as rotas do Nodra no gateway? → R: Arquivo `*.locations` com fonte no repositório do produto, no padrão do GarageMotor.

## Premissas

- As funcionalidades de produto do MVP (busca, wiki links, backlinks, anexos, autosave e command palette) ficam fora do escopo; dependem da revisão humana das specs 001–008.
- O laboratório local Podman (`tools/scripts/start-local-lab.ps1`) é o ambiente das histórias 4, 5 e 7.
- Os secrets de `quality` (`DEPLOY_SSH_KEY`, `DEPLOY_SSH_KNOWN_HOSTS`) são cadastrados pelo operador; a IA nunca lê nem copia valores.
- A matriz de gates fica em `docs/` e é atualizada a cada história concluída.
