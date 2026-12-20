# Passo a Passo: Como Executar o Script de Testes de Regressão

Este guia explica detalhadamente como utilizar os scripts `run_regression_test.bat` e `run_regression_test.ps1` para validar se os arquivos `.java` refatorados por uma LLM mantêm o funcionamento original (compilação e testes unitários).

---

## 1. Pré-requisitos

1. **Java JDK instalado** (ex.: OpenJDK 8 ou 11 configurado no `PATH`).
2. **Conexão com a internet na primeira execução de cada projeto**:
   * O script baixa automaticamente o repositório completo do commit diretamente do GitHub.
   * Caso você não tenha o **Maven** (`mvn`) instalado no computador, o script baixa automaticamente uma versão portátil do Apache Maven 3.9.6 em `temp_test_workspace/.tools/` na primeira vez.
3. Estar com o terminal (**PowerShell** ou **Prompt de Comando / CMD**) aberto na pasta raiz do repositório:
   ```powershell
   cd D:\ProjetosP\RMinerEvaluationTools
   ```

> **Dica**: Prefira executar sempre o arquivo **`.bat`** (`.\run_regression_test.bat`), pois ele já contorna automaticamente a restrição de segurança `ExecutionPolicy` do PowerShell no Windows.

---

## 2. Parâmetros Disponíveis

| Parâmetro | Obrigatório? | Valor Padrão | Descrição |
| :--- | :---: | :---: | :--- |
| `-ProjectFolder` | **Sim** | — | Nome da pasta do commit dentro de `projects/` (ex.: `"jedis-6c3dde45"`, `"Activiti-53036cec"`). |
| `-SourceSubfolder` | Não | `"curr"` | Qual subpasta de `projects/<ProjectFolder>` será injetada no projeto completo (`"curr"` ou `"prev"`). |
| `-CustomSourceDir` | Não | `""` | Caminho de uma pasta externa contendo os arquivos `.java` refatorados pela LLM (mantendo a estrutura de pacotes). Se informado, substitui o uso de `curr/` ou `prev/`. |
| `-BaseCommit` | Não | `"curr"` | Qual versão base do repositório completo será baixada do GitHub (`"curr"` = commit filho; `"prev"` = commit pai). |
| `-TestFilter` | Não | Auto | Filtro de classes ou métodos de teste (ex.: `"ProtocolTest"`, `"AsyncTaskTest,EmailServiceTaskTest"`, `"ConnectionTest#checkWrongPort"`). Se omitido, o script tenta detectar automaticamente os testes relacionados. |
| `-RunBaseline` | Não | Desativado | Quando incluído, executa os testes primeiro no commit **original** (sem as alterações da LLM) e depois **com** os arquivos refatorados, exibindo a comparação no final. |
| `-CompileOnly` | Não | Desativado | Quando incluído, executa apenas a compilação do projeto e dos testes (`mvn test-compile` / `gradle testClasses`), sem rodar a suíte JUnit. |

---

## 3. Passo a Passo do Fluxo de Trabalho com LLM

### Passo 1: Preparar os arquivos refatorados pela LLM
Você tem duas opções para organizar os arquivos `.java` modificados pela LLM:

* **Opção Recomendada (Pasta Separada)**: Salve os arquivos refatorados pela LLM em uma pasta separada mantendo a mesma árvore interna de diretórios de `curr/` (por exemplo: `D:\ProjetosP\RMinerEvaluationTools\llm_outputs\jedis-6c3dde45\src\main\java\...`). Assim, você preserva a pasta `projects/<Projeto>/curr` original intacta.
* **Opção Direta (Sobrescrever `curr/`)**: Faça um backup da pasta `projects/<Projeto>/curr` original e salve os arquivos gerados pela LLM diretamente dentro de `projects/<Projeto>/curr`.

---

### Passo 2: Executar o script no terminal

Abra o terminal na raiz `D:\ProjetosP\RMinerEvaluationTools` e escolha o comando conforme a sua necessidade:

#### Cenário A: Rodar Baseline + Teste de Regressão filtrando uma classe de teste
Ideal para verificar primeiro se o projeto original passa no teste e, em seguida, se o código refatorado continua passando:
```powershell
.\run_regression_test.bat -ProjectFolder "jedis-6c3dde45" -TestFilter "ProtocolTest" -RunBaseline
```

#### Cenário B: Testar arquivos da LLM que estão em uma pasta separada (`-CustomSourceDir`)
Se você salvou a resposta da LLM em outra pasta sem mexer na pasta `projects/` original:
```powershell
.\run_regression_test.bat -ProjectFolder "jedis-6c3dde45" -CustomSourceDir ".\llm_outputs\jedis-6c3dde45" -TestFilter "ProtocolTest" -RunBaseline
```

#### Cenário C: Rodar com detecção automática de testes e submódulos
Se você não informar `-TestFilter`, o script procura automaticamente arquivos `*Test.java` dentro da pasta modificada e no repositório completo:
```powershell
.\run_regression_test.bat -ProjectFolder "Activiti-53036cec" -RunBaseline
```

#### Cenário D: Apenas verificar se o código da LLM compila sem erros (`-CompileOnly`)
Muito útil para uma checagem rápida de sintaxe, tipos e assinaturas antes de rodar testes demorados:
```powershell
.\run_regression_test.bat -ProjectFolder "jedis-6c3dde45" -CompileOnly
```

#### Cenário E: Filtrar métodos específicos dentro de uma classe de teste
Caso uma classe de teste tenha alguns métodos que exigem banco de dados/servidor externo (como Redis) e outros métodos puramente unitários, você pode filtrar apenas os métodos desejados usando `#` e `+`:
```powershell
.\run_regression_test.bat -ProjectFolder "jedis-6c3dde45" -TestFilter "ConnectionTest#checkUnkownHost+checkWrongPort"
```

---

### Passo 3: Interpretar o Resultado

Ao final da execução, o script exibe um bloco de resumo no terminal:

```text
=================================================================
 RESUMO DO TESTE DE REGRESSÃO (jedis-6c3dde45)
=================================================================
 Baseline (Original)   : PASSOU (Código 0)
 Código Refatorado     : PASSOU (Código 0) - Funcionamento mantido!
=================================================================
```

* **`PASSOU (Código 0)`**: Todos os arquivos `.java` refatorados compilaram perfeitamente junto com o restante do projeto e todos os testes unitários executados passaram sem falhas.
* **`FALHOU (Código 1)`**:
  * Se `Baseline (Original)` **passou** e `Código Refatorado` **falhou**: A refatoração da LLM introduziu um erro de compilação (`COMPILATION ERROR` no log) ou quebrou o comportamento esperado (`Failures` / `Errors` no resumo do JUnit).
  * Se ambos (`Baseline` e `Código Refatorado`) **falharam**: O commit histórico possui alguma dependência externa (como um banco de dados local não iniciado ou dependência antiga quebrada). Nesse caso, verifique o log para filtrar apenas testes unitários puros com `-TestFilter` ou valide a compilação com `-CompileOnly`.

---

## 4. O Que é Criado na Pasta `temp_test_workspace/`?

Durante a execução, o script gerencia automaticamente a pasta `temp_test_workspace/` na raiz do projeto:

* `temp_test_workspace/.tools/apache-maven-3.9.6/`: Instalação portátil do Maven (baixada apenas uma vez).
* `temp_test_workspace/<Projeto>-curr.zip`: Arquivo `.zip` baixado do GitHub (em cache para não precisar baixar novamente).
* `temp_test_workspace/<Projeto>-curr-full/`: Projeto completo extraído onde o build e os testes são executados.
* `temp_test_workspace/<Projeto>-curr-clean-backup/`: Backup automático dos arquivos originais do commit antes de qualquer injeção. **Graças a esse backup, você pode rodar o script quantas vezes quiser com diferentes saídas da LLM**, pois ele restaura o estado limpo antes de cada nova execução.

---

## 5. Verificando se a Refatoração Condiz com `prev/` e o Oráculo (`run_refactoring_check.bat`)

Após confirmar que o funcionamento foi mantido nos testes de regressão, execute o script [`run_refactoring_check.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_refactoring_check.bat) para comparar `prev/` com `curr/` (ou com a pasta da LLM) usando o **RefactoringMiner 2.0** ([`CompareProjectFoldersLLM.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/CompareProjectFoldersLLM.java)) e cruzar o resultado com o gabarito do oráculo (`data.json`):

### 5.1 Comparar `prev/` e `curr/` da própria pasta do projeto
```powershell
.\run_refactoring_check.bat -ProjectFolder "Activiti-53036cec"
```
Ou para o `jedis-6c3dde45`:
```powershell
.\run_refactoring_check.bat -ProjectFolder "jedis-6c3dde45"
```

### 5.2 Comparar `prev/` com uma pasta separada contendo o código gerado pela LLM
```powershell
.\run_refactoring_check.bat -ProjectFolder "Activiti-53036cec" -CustomCurrDir "D:\minhas_refatoracoes_llm\Activiti-53036cec\curr"
```

### 5.3 O que o relatório exibe
1. **Lista de refatorações detectadas** entre `prev/` e `curr/` (incluindo quantidade de instruções mapeadas no `UMLOperationBodyMapper` para métodos extraídos/movidos/renomeados/inlined).
2. **Comparação automática com o Oráculo (`data.json`)**:
   * **Confirmadas em `curr` (`TP`)**: Refatorações esperadas que foram preservadas/reproduzidas.
   * **Não encontradas (`FN`)**: Refatorações esperadas no commit que não foram detectadas na versão da LLM.
   * **Extras / Divergentes**: Novas refatorações introduzidas pela LLM além do gabarito.
3. **Métricas de Conformidade**: Precisão, Recall e código de saída (`0` se todas as refatorações esperadas foram preservadas, `1` caso contrário).


