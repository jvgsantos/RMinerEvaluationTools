# Mapeamento das Refatorações *Extract Method* (Artigo RefactoringMiner 2.0 & Projeto)

Este documento consolida o mapeamento completo das refatorações da família **Extract Method** sob duas perspectivas complementares:
1. **Fundamentação Teórica, Algoritmos e Regras de Detecção** propostos no artigo *RefactoringMiner 2.0* (Tsantalis, Ketkar e Dig, IEEE TSE 2020).
2. **Arquitetura de Código, Ferramentas e Conjunto de Dados Local** disponíveis neste repositório ([`README.md`](file:///d:/ProjetosP/RMinerEvaluationTools/README.md)), conectando o oráculo ([`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json)) às 536 pastas de commits em `projects/<Projeto>-<sha8>/`.

> **Catálogo Completo em CSV:** Todas as **1.133 instâncias válidas** (`967 Extract Method` + `166 Extract And Move Method`) mapeadas para suas respectivas pastas em `projects/` estão salvas em [`Docs/extract_methods_catalogo_completo.csv`](file:///d:/ProjetosP/RMinerEvaluationTools/Docs/extract_methods_catalogo_completo.csv).

---

## 1. Taxonomia da Família *Extract Method* no Artigo e no Projeto

Tanto no artigo (Tabelas 1, 4, 6 e 8) quanto no código-fonte do RefactoringMiner 2.0, a extração de métodos abrange três variações:

| Variante | Nome no Oráculo (`data.json`) | Enum no Código ([`RefactoringType.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/api/RefactoringType.java)) | Escopo Espacial |
| :--- | :--- | :--- | :--- |
| **Extract Method (Local)** | `"Extract Method"` | `EXTRACT_OPERATION` | Extração de código para um novo método **dentro da mesma classe** (incluindo classes renomeadas ou movidas). |
| **Extract & Move Method** | `"Extract And Move Method"` | `EXTRACT_AND_MOVE_OPERATION` | Extração de código de um método da classe `A` para um novo método declarado em **outra classe** `B` (superclasse, subclasse, inner/outer class ou classe colaboradora). |
| **Nested Extract Method** | `"Extract Method"` *(múltiplas instâncias)* | `EXTRACT_OPERATION` *(via `CallTree`)* | Extração aninhada em múltiplos níveis (`m_a -> m_b1 -> m_b2 ...`) em um único commit (ex.: *git squash*). Reportada no oráculo como múltiplas entradas `"Extract Method"`. |

---

## 2. Como o RefactoringMiner 2.0 Detecta *Extract Method* (Baseado no Artigo)

Diferentemente do **RefDiff** (que representa corpos de métodos como *bags of tokens* ponderados por TF-IDF com limiar de similaridade) e do **GumTreeDiff** (que calcula scripts genéricos de edição em AST), o **RefactoringMiner 2.0** opera **sem limiares de similaridade (*thresholds*)** e **sem exigir compilação** do código-fonte.

```mermaid
flowchart TD
    A["Fase 1: Casamento Top-Down por Assinatura Idêntica (TD=, M=, F=)"] --> B["Fase 2: Casamento Bottom-Up por Localidade Espacial"]
    B --> C["1º Change Method Signature (Sub-regra 3 detecta renomeação + Extract Method sobreposto)"]
    C --> D["2º Extract Method Local (Mesma classe: ma, ma' em M= e mb em M+)"]
    D --> E["Construção de Árvore Parcial de Chamadas (BFS para Nested Extract Method)"]
    E --> F["Pré-processamento de Statements: Abstração + Argumentização"]
    F --> G["Algoritmo 1 & 2: Casamento em 3 Rodadas + Replacements AST + Heurísticas Tabela 3"]
    G --> H["3º Move Method -> 4º Extract & Move Method (Entre classes distintas)"]
    H --> I["Inferência de Refatorações Sub-Método sobre os Replacements do Método Extraído"]
```

### 2.1 Pré-processamento e Casamento de Instruções (Seção 3)
Ao extrair um método, o código sofre transformações mecânicas que derrubam métricas textuais tradicionais (no exemplo da **Figura 2** do artigo, pasta local `projects/hazelcast-76d7f5e3`, a similaridade de Levenshtein cai para `0.32` e a de bigramas para `0.30`). O algoritmo trata isso em 4 etapas:

1. **Abstração (*Abstraction*, Seção 3.2):** Remove invólucros sintáticos quando expressões extraídas passam a ser retornadas por `return` no novo método. Quando ambas as instruções comparadas seguem os formatos `expression;`, `return expression;`, `Type var = expression;`, `var = expression;` ou `if/while/switch/try(expression)`, elas são abstraídas para `expression` antes da comparação.
2. **Argumentização (*Argumentization*, Seção 3.2):** Quando código duplicado ou parametrizado é extraído, os nomes dos parâmetros no método extraído (`m_b`) são substituídos pelos argumentos reais passados na chamada feita pelo método de origem após a refatoração (`m_a'`). Em extrações aninhadas (Seção 4.4), essa substituição é **propagada ao longo da árvore de chamadas**.
3. **Casamento em 3 Rodadas (Algoritmo 1) + Substituições Sintáticas de AST (Algoritmo 2):**
   - Casa primeiro instruções-folha (*leaf statements*) e depois blocos compostos (*composite statements*):
     - **Rodada 1:** Representação textual idêntica e mesma profundidade de aninhamento (`depth`).
     - **Rodada 2:** Representação textual idêntica independentemente da profundidade (`depth`).
     - **Rodada 3:** Instruções que se tornam textualmente idênticas após substituições sintaticamente válidas de nós AST (`Variable`, `Method Invocation`, `Type`, `Literal`, `Operator`, incluindo cadeias no padrão *Fluent Interface* / `Builder` da **Figura 3**).
4. **Heurísticas para Instruções Inteiras (Seção 3.3, Tabela 3):** Permitem casar chamadas de método e instanciações que cobrem toda a instrução quando há inserção/remoção/fusão/encapsulamento de argumentos, substituição de atribuição de campo por *setter* ou construtor por cadeia `Builder`.

### 2.2 Regras Formais e Ordem de Exame (Seções 4.2 a 4.4, Tabela 4)
A ordem de exame segue a **localidade espacial** (do escopo mais restrito ao mais global), removendo elementos casados a cada etapa para reduzir ruído:

* **Interação com *Change Method Signature* (Sub-regra ③, Tabela 4):** Quando um método tem sua assinatura modificada e, no mesmo commit, uma grande porção de seu corpo é extraída (`|U_T1| > |M|`), a regra geral falharia. A sub-regra ③ garante o casamento exigindo:
  $$|M| > |U_{T_2}| \land \text{locationHeuristic}(m_a, m_b) \land \exists \text{extract}(m_a, m_x)$$
* **Regra Formal — *Extract Method* ($m_b$ extraído de $m_a$):**
  $$\exists (M, U_{T_1}, U_{T_2}) = \text{matching}(m_a.b, m_b.b) \mid (m_a, m_{a'}) \in M^= \land m_b \in M^+ \land m_a.c = m_b.c \land \neg\text{calls}(m_a, m_b) \land \text{calls}(m_{a'}, m_b) \land |M| > |U_{T_2}|$$
* **Regra Formal — *Extract & Move Method* ($m_b$ extraído de $m_a$ e movido para $m_b.c$):**
  $$\exists (M, U_{T_1}, U_{T_2}) = \text{matching}(m_a.b, m_b.b) \mid (m_a, m_{a'}) \in M^= \land m_b \in M^+ \land m_a.c \neq m_b.c \land \neg\text{calls}(m_a, m_b) \land \text{calls}(m_{a'}, m_b) \land |M| > |U_{T_2}| \land (td_a, td_{a'}) \in TD^= \land m_a \in td_a \land \text{importsType}(td_{a'}, m_b.c)$$
* **Extensão — *Nested Extract Method* (Seção 4.4, Figura 4):** Constrói uma árvore parcial de chamadas (*partial call tree*) a partir de $m_{a'}$ contendo apenas métodos recém-adicionados ($m_b^* \in M^+$) e percorre-a em largura (**BFS**). Instruções não casadas de um método extraído que apenas invocam o próximo método na árvore parcial são ignoradas na contagem de $|U_{T_2}|$.
* **Refatorações Sub-Método Aninhadas (Seções 4.3 e 4.4):** As substituições de nós AST registradas dentro do método extraído alimentam a detecção de refatorações de baixo nível sobrepostas (como `Rename Variable`, `Extract Variable`, `Parameterize Variable` e `Change Variable Type`).

### 2.3 Desempenho Comparativo Reportado no Artigo (Tabela 8)

| Ferramenta | *Extract Method* (Precisão) | *Extract Method* (Recall) | *Extract & Move Method* (Precisão) | *Extract & Move Method* (Recall) |
| :--- | :---: | :---: | :---: | :---: |
| **RefactoringMiner 2.0** | **99,8%** | **95,8%** | **100,0%** | **54,2%** |
| RefactoringMiner 1.0 | 97,6% | 75,5% | 73,3% | 19,9% |
| RefDiff 0.1.1 | 94,6% | 79,3% | 65,6% | **75,9%** *(limiar leniente)* |
| RefDiff 1.0 | 98,7% | 39,8% | 91,5% | 25,9% |
| RefDiff 2.0 | 98,5% | 61,4% | 63,7% | 39,2% |
| GumTreeDiff 2.1.2 | *Não suporta* | *Não suporta* | *Não suporta* | *Não suporta* |

> **Observação sobre o GumTreeDiff (Seção 5.4):** Quando grande parte do corpo de um método é extraída para um novo método, o GumTreeDiff tende a casar a declaração do método original no commit pai com o método extraído no commit filho, gerando falsos positivos de `Rename Method`.

---

## 3. Mapeamento no Código-Fonte do Projeto (`RMinerEvaluationTools`)

### 3.1 Implementação no RefactoringMiner 2.0 (`DatasetCharacteristics/RefactoringMiner`)

| Arquivo / Classe | Papel na Detecção e Representação de *Extract Method* |
| :--- | :--- |
| [`RefactoringType.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/api/RefactoringType.java#L13-L34) | Define `EXTRACT_OPERATION` (`"Extract Method (.+) extracted from (.+) in class (.+)"`) e `EXTRACT_AND_MOVE_OPERATION` (`"Extract And Move Method (.+) extracted from (.+) in class (.+) & moved to class (.+)"`). |
| [`ExtractOperationRefactoring.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationRefactoring.java#L21-L244) | Representa a refatoração detectada (`extractedOperation`, `sourceOperationBeforeExtraction`, `sourceOperationAfterExtraction`, `extractedOperationInvocations`, `replacements`, `bodyMapper`). Classifica automaticamente entre `EXTRACT_OPERATION` e `EXTRACT_AND_MOVE_OPERATION` ([linhas 168–172](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationRefactoring.java#L168-L172)) e fornece os intervalos de linhas `leftSide()` e `rightSide()`. |
| [`ExtractOperationDetection.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationDetection.java#L23-L299) | Motor principal de detecção:<br>• `check()` e `processAddedOperation()` ([linhas 39–127](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationDetection.java#L39-L127)): localizam invocações do método adicionado, constroem a `CallTree` (`generateCallTree()`) e percorrem em BFS (`getNodesInBreadthFirstOrder()`) para **extrações aninhadas**.<br>• `createMapperForExtractedMethod()` ([linhas 203–229](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationDetection.java#L203-L229)): monta o `parameterToArgumentMap` (**argumentização**) e resolve métodos *delegate* (`findDelegateMethod()`).<br>• `extractMatchCondition()` ([linhas 231–260](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/ExtractOperationDetection.java#L231-L260)): avalia a regra `|M| > |U_T2|` com refinamentos práticos (ex.: métodos de 1 instrução, filtro de `catch`/`throw` isolados e `argumentExtractedWithDefaultReturnAdded`). |
| [`UMLClassBaseDiff.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/UMLClassBaseDiff.java#L92-L102) | Orquestra a ordem intra-classe em `process()` (`checkForOperationSignatureChanges()` → `checkForInlinedOperations()` → `checkForExtractedOperations()` nas [linhas 1563–1581](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/UMLClassBaseDiff.java#L1563-L1581)), repassando o `bodyMapper` para `processMapperRefactorings()` inferir refatorações sub-método no código extraído. |
| [`UMLModelDiff.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/UMLModelDiff.java#L1812-L1927) | Executa a detecção inter-classes: `checkForExtractedOperationsWithinMovedMethod()` ([linhas 1126–1145](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/UMLModelDiff.java#L1126-L1145)) para extrações dentro de métodos movidos, e `checkForExtractedAndMovedOperations()` ([linhas 1812–1927](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/diff/UMLModelDiff.java#L1812-L1927)) para **Extract & Move Method** (mapeando `this.` vs. campos/receptores, herança, inner/outer classes e dependências de importação). |
| [`UMLOperationBodyMapper.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/decomposition/UMLOperationBodyMapper.java) | Implementa os Algoritmos 1 e 2 do artigo (abstração, argumentização, casamento de instruções em rodadas e substituições de nós AST). |

### 3.2 Outras Ferramentas e Scripts de Validação no Projeto

* **RefDiff 2.x** ([`CstComparator.java`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/diff/CstComparator.java#L355-L395)): Em `matchExtract()`, calcula os tokens removidos do método original (`removedSource`) e compara com o corpo do método novo (`bodySourceN2`) via similaridade parcial ponderada por TF-IDF contra o limiar fixo `0.5`, emitindo `EXTRACT` (mesma classe) ou `EXTRACT_MOVE` (classe diferente).
* **RefDiff 0.1.1 e 1.0** ([`README.md`](file:///d:/ProjetosP/RMinerEvaluationTools/README.md#L16-L18)): Adaptados neste repositório para classificar como `Extract And Move Method` extrações cujos métodos de origem e destino pertencem a classes diferentes (desde que a classe não tenha sido renomeada/movida).
* **Scripts de Experimentação com LLM no Repositório**:
  - [`CompareProjectFoldersLLM.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/CompareProjectFoldersLLM.java) e [`run_refactoring_check.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_refactoring_check.bat): Comparam `prev/` com `curr/` (ou saída customizada de LLM) via RefactoringMiner 2.0 e confrontam automaticamente as refatorações `Extract Method` detectadas com o gabarito do `data.json`.
  - [`run_regression_test.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.bat): Baixa o snapshot completo do commit no GitHub, injeta os arquivos refatorados e executa a suíte de testes JUnit (Maven/Gradle) para comprovar ausência de regressão.

---

## 4. Mapeamento Quantitativo no Oráculo (`data.json` ↔ `projects/`)

Descontando os 2 commits listados em [`deleted_commits.txt`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/deleted_commits.txt), o oráculo principal ([`DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json)) possui **536 commits ativos**, mapeados **1 para 1** (sem nenhuma pasta ausente) para os **536 diretórios** em `projects/<Projeto>-<8_digitos_SHA1>/`.

### 4.1 Resumo Estatístico Geral

| Métrica | `Extract Method` | `Extract And Move Method` | Total Combinado |
| :--- | :---: | :---: | :---: |
| **Instâncias Válidas no `data.json` atual (`TP` + `CTP`)** | **967** (`960 TP` + `7 CTP`) | **166** (`108 TP` + `58 CTP`) | **1.133** |
| *Instâncias `TP` no snapshot da Tabela 8 do artigo* | *957* | *166* | *1.123* |
| **Falsos Positivos registrados no `data.json` (`FP`)** | 60 | 111 | 171 |
| **Commits (pastas em `projects/`) com ao menos 1 caso** | **327** *(61,0% do dataset)* | **49** *(9,1% do dataset)* | **346** *(64,6% do dataset)* |
| **Repositórios distintos abrangidos** | **140** | **36** | **145** |
| **Commits "Puros"** *(apenas `Extract Method` no commit)* | **124 pastas** | 0 pastas | — |
| **Commits "Puros" com `*Test*.java` em `curr/`** | **47 pastas** | — | — |

*(Nota: A variação entre 957 na Tabela 8 do artigo e 967 no `data.json` de `DatasetCharacteristics` decorre de validações adicionais incorporadas ao oráculo; nas cópias anteriores em `RefDiff0.1.1` e `RefDiff2x`, os totais são 958 e 962).*

---

### 4.2 Estudos de Caso do Artigo Mapeados para `projects/`

Todos os commits usados como exemplos e estudos de caso de *Extract Method* no artigo estão disponíveis localmente na pasta `projects/`:

| Referência no Artigo | Fenômeno Ilustrado | Pasta Local em `projects/` | `Extract Method` (TP) | Total de Refatorações no Commit |
| :--- | :--- | :--- | :---: | :---: |
| **Figura 2** (pág. 6 e 11) | Abstração + Argumentização + *Change Method Signature* (sub-regra ③) em `createAddresses` | `projects/hazelcast-76d7f5e3` | 6 | 17 |
| **Figura 3** (pág. 8) | Extração de cadeia *Fluent Interface* (`Builder`) com baixa similaridade textual (`0.47`) | `projects/deeplearning4j-91cdfa1f` | 2 | 4 |
| **Figura 4 & Tabela 6** (pág. 13–14) | *Nested Extract Method* em 3 níveis (`differentEventTypes` → `createPreparedEvent` → `createEnvironment` → `mockPropertySource`) | `projects/spring-boot-becced5f` | 6 | 6 *(Puro)* |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/jadx-2d8d4164` | 13 | 25 |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/JGroups-f1533756` | 2 | 5 |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/buck-7e104c3e` | 6 | 7 |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/closure-compiler-ea966433` | 3 | 6 |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/checkstyle-5a9b7249` | 2 | 2 *(Puro)* |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/j2objc-d05d92de` | 3 | 3 *(Puro)* |
| **Tabela 6** (pág. 13) | *Nested Extract Method* | `projects/infinispan-04303072` | 5 | 5 *(Puro + Teste)* |

---

### 4.3 Top 15 Pastas com Maior Volume de *Extract Method* e *Extract & Move Method*

| Pasta em `projects/` | Repositório | `Extract Method` | `Extract & Move Method` | Total TP/CTP no Commit |
| :--- | :--- | :---: | :---: | :---: |
| `projects/robovm-bf5ee44b` | `robovm/robovm` | **254** | 0 | 400 |
| `projects/feign-b2b40853` | `Netflix/feign` | **47** | 0 | 54 |
| `projects/spring-boot-cb98ee25` | `spring-projects/spring-boot` | **19** | 0 | 19 *(Puro)* |
| `projects/hazelcast-30c4ae09` | `hazelcast/hazelcast` | **16** | 0 | 136 |
| `projects/closure-compiler-545a7d02` | `google/closure-compiler` | **14** | 0 | 19 |
| `projects/jadx-2d8d4164` | `skylot/jadx` | **13** | 0 | 25 |
| `projects/vert.x-0ef66582` | `eclipse/vert.x` | **12** | **15** | 30 |
| `projects/jbpm-a739d16d` | `droolsjbpm/jbpm` | **11** | 0 | 14 |
| `projects/infinispan-8f446b6d` | `infinispan/infinispan` | **10** | **15** | 119 |
| `projects/android_frameworks_base-910397f2` | `CyanogenMod/android_frameworks_base` | **9** | 0 | 22 |
| `projects/jOOQ-227254cf` | `jOOQ/jOOQ` | **9** | 0 | 9 *(Puro)* |
| `projects/neo4j-5fa74fbb` | `neo4j/neo4j` | **9** | 0 | 12 |
| `projects/bitcoinj-12602650` | `bitcoinj/bitcoinj` | **8** | **20** | 59 |
| `projects/infinispan-ce4f6292` | `infinispan/infinispan` | **8** | 1 | 52 |
| `projects/jersey-d57b1401` | `jersey/jersey` | **8** | 0 | 27 |

---

### 4.4 Lista Completa dos 47 Commits "Puros" de *Extract Method* com Classes de Teste em `curr/`

Estes 47 diretórios possuem **exclusivamente** refatorações `Extract Method` no oráculo e contêm arquivos `*Test*.java` modificados em `curr/`, tornando-os candidatos ideais para experimentos controlados com LLMs usando [`run_regression_test.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.bat) e [`run_refactoring_check.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_refactoring_check.bat):

| Pasta em `projects/` | Repositório | Qtd. `Extract Method` | Classes de Teste em `curr/` |
| :--- | :--- | :---: | :--- |
| `projects/spring-boot-cb98ee25` | `spring-projects/spring-boot` | 19 | `WebMvcAutoConfigurationTests.java` |
| `projects/voltdb-669e0722` | `VoltDB/voltdb` | 6 | `TestClientInterface.java, TestJSONInterface.java, TestSystemProcedureSuite.java` |
| `projects/infinispan-04303072` | `infinispan/infinispan` | 5 | `DistributedStreamIteratorTest.java` |
| `projects/intellij-community-a9734197` | `JetBrains/intellij-community` | 4 | `JavaFXRenameTest.java` |
| `projects/java-driver-9de5f0d4` | `datastax/java-driver` | 3 | `AbstractRetryPolicyIntegrationTest.java, DefaultRetryPolicyIntegrationTest.java` |
| `projects/wildfly-d7675fb0` | `wildfly/wildfly` | 2 | `EJBNameWildcardTestCase.java` |
| `projects/grails-core-480537e0` | `grails/grails-core` | 2 | `TestMixinRuntimeSupport.java, TestForTransformation.java, TestMixinTransformation.java` |
| `projects/crate-d5f10a49` | `crate/crate` | 2 | `MetaDataToASTNodeResolverTest.java, TestingTableInfo.java` |
| `projects/presto-b7f4914d` | `facebook/presto` | 2 | `AbstractTestQueries.java` |
| `projects/vaadin-0f9d0b0b` | `vaadin/vaadin` | 2 | `GridEditorFrozenColumnsUITest.java, GridEditorUITest.java, GridEditorClientTest.java, GridEditorTest.java` |
| `projects/cassandra-1a2c1bcd` | `apache/cassandra` | 2 | `CompactionsCQLTest.java` |
| `projects/jbpm-83cfa215` | `droolsjbpm/jbpm` | 2 | `HTWorkItemHandlerBaseTest.java` |
| `projects/camel-ab1d1dd7` | `apache/camel` | 1 | `SjmsBatchConsumerTest.java, SjmsBatchEndpointTest.java` |
| `projects/metrics-4c6ab3d7` | `dropwizard/metrics` | 1 | `GraphiteReporterTest.java` |
| `projects/intellij-community-1b70adbf` | `JetBrains/intellij-community` | 1 | `DataFlowInspectionTest.java` |
| `projects/buck-db024f5e` | `facebook/buck` | 1 | `AuditTestsCommand.java, AuditDependenciesCommandTest.java` |
| `projects/cassandra-b70f7ea0` | `apache/cassandra` | 1 | `ColumnFamilyStoreTest.java` |
| `projects/cassandra-2b0a8f6b` | `apache/cassandra` | 1 | `PartitionTest.java` |
| `projects/gwt-892d1760` | `gwtproject/gwt` | 1 | `AbstractCellTableTestBase.java` |
| `projects/jOOQ-58a4e74d` | `jOOQ/jOOQ` | 1 | `ConvertAllTest.java` |
| `projects/hydra-66492381` | `addthis/hydra` | 1 | `TestConcurrentTree.java, TestTreeSerializationVersions.java` |
| `projects/helios-cc02c00b` | `spotify/helios` | 1 | `JobValidatorTest.java, JobTest.java, ContainerHostNameTest.java, IdMismatchJobCreateTest.java, JobCreateTest.java, SystemTestBase.java` |
| `projects/buck-89973a5e` | `facebook/buck` | 1 | `AppleTestDescription.java, AppleBundleIntegrationTest.java, InfoPlistSubstitutionTest.java, ProvisioningProfileCopyStepTest.java, ProvisioningProfileMetadataTest.java` |
| `projects/openhab-f25fa3ae` | `openhab/openhab` | 1 | `DateTimeTypeTest.java` |
| `projects/checkstyle-2f7481ee` | `checkstyle/checkstyle` | 1 | `RedundantModifierTest.java` |
| `projects/jetty.project-837d1a74` | `eclipse/jetty.project` | 1 | `ProxyServletTest.java` |
| `projects/buck-6c93f15f` | `facebook/buck` | 1 | `MiniAaptTest.java` |
| `projects/voltdb-deb8e5ca` | `VoltDB/voltdb` | 1 | `TestApproxCountDistinctSuite.java` |
| `projects/baasbox-d949fe90` | `baasbox/baasbox` | 1 | `AdminImportTest_issue_726.java` |
| `projects/async-http-client-f01d8610` | `AsyncHttpClient/async-http-client` | 1 | `OAuthSignatureCalculatorTest.java` |
| `projects/core-8ea46f48` | `wicketstuff/core` | 1 | `FoundationTabTest.java` |
| `projects/infinispan-03573a65` | `infinispan/infinispan` | 1 | `DataRehashedEventTest.java` |
| `projects/sms-backup-plus-c265bde2` | `jberkel/sms-backup-plus` | 1 | `OAuth2TokenTest.java` |
| `projects/spring-data-rest-b7cba6a7` | `spring-projects/spring-data-rest` | 1 | `AbstractWebIntegrationTests.java, CommonWebTests.java, TestMvcClient.java, AlpsControllerIntegrationTests.java, JpaWebTests.java, MongoWebTests.java, Neo4jWebTests.java, SecurityIntegrationTests.java, SolrWebTests.java, ExceptionHandlingCustomizationIntegrationTests.java` |
| `projects/jodd-722ef915` | `oblac/jodd` | 1 | `EncodingTest.java` |
| `projects/nutz-6599c748` | `nutzam/nutz` | 1 | `CndTest.java` |
| `projects/orientdb-1089957b` | `orientechnologies/orientdb` | 1 | `TestImportRewriteLinks.java` |
| `projects/morphia-70a25d4a` | `mongodb/morphia` | 1 | `TestMapping.java` |
| `projects/drools-7ffc62aa` | `droolsjbpm/drools` | 1 | `JpaPersistentStatefulSessionTest.java` |
| `projects/deeplearning4j-3d080545` | `deeplearning4j/deeplearning4j` | 1 | `CaffeTest.java` |
| `projects/deeplearning4j-c50064ef` | `deeplearning4j/deeplearning4j` | 1 | `TestOptimizers.java` |
| `projects/presto-8b1f5ce4` | `facebook/presto` | 1 | `TestExpressionInterpreter.java` |
| `projects/camel-cb0935e3` | `apache/camel` | 1 | `QuartzComponentCamelContextSharedSchedulerTest.java` |
| `projects/hive-5f78f9ef` | `apache/hive` | 1 | `TestInputOutputFormat.java` |
| `projects/morphia-5db323b9` | `mongodb/morphia` | 1 | `TestMapping.java` |
| `projects/auto-8967e7c3` | `google/auto` | 1 | `AutoAnnotationCompilationTest.java` |
| `projects/giraph-add1d4f0` | `apache/giraph` | 1 | `KryoWritableTest.java` |
