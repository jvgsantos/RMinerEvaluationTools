# Guia Completo: Estrutura de Testes (`prev` e `curr`) e Pipeline de Avaliação com LLM

Este documento consolida todas as informações sobre como os testes de detecção de refatoração funcionam sobre a pasta `projects/` (estruturas `prev` e `curr`), como validar se uma refatoração gerada por LLM mantém o comportamento original (testes de regressão) e como verificar se a refatoração aplicada condiz com o oráculo do **RefactoringMiner 2.0**.

---

## 1. Estrutura da Pasta `projects/` (`prev` e `curr`)

A pasta `projects/` funciona como um **cache local dos arquivos alterados em cada um dos 536 commits** do oráculo avaliado no artigo do RefactoringMiner 2.0. O objetivo dessa estrutura é permitir que as ferramentas analisem os commits sem precisar clonar repositórios inteiros nem executar `git checkout` repetidas vezes.

Cada subpasta dentro de `projects/` segue a nomenclatura `<NomeDoProjeto>-<8_primeiros_digitos_do_SHA1>` (ex.: `projects/Activiti-53036cec`) e contém dois diretórios:

* **`prev/` (Previous — Commit Pai)**: Contém a estrutura de pacotes e os arquivos `.java` que foram **modificados, removidos ou renomeados**, exatamente como estavam **antes** do commit.
* **`curr/` (Current — Commit Filho)**: Contém a estrutura de pacotes e os arquivos `.java` que foram **modificados, adicionados ou renomeados**, exatamente como ficaram **depois** do commit.

> **Nota**: Conforme descrito nas Seções 1 e 4.1 do artigo do RefactoringMiner 2.0, analisar apenas os arquivos adicionados, removidos e modificados entre duas revisões (em vez de todos os arquivos do repositório) reduz drasticamente o tempo de execução e diminui a probabilidade de casamentos incorretos entre elementos de código.

---

## 2. Como os Testes Automatizados Leem e Processam `prev` e `curr`

No repositório, as ferramentas consomem os arquivos modificados de cada commit e comparam os resultados com o oráculo (`data.json`).

### 2.1. Fluxo no RefDiff 2.x (Compara conjuntos de arquivos antes/depois)
1. **Início do Teste**: O teste JUnit `TestAllRefactoringsRD.testAllRefactorings` (`RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/TestAllRefactoringsRD.java`) lê o caminho de `projects/` no arquivo `paths.properties`, carrega os dados do oráculo via `RefactoringPopulatorRD.feedRefactoringsInstances` e executa `TestBuilderRD.assertExpectations1`.
2. **Localização de `prev` e `curr`**: Para cada commit, `RefDiff.computeDiffForCommit` aciona `GitHelper.getSourcesBeforeAndAfterCommit1` (`RefDiff2x/refdiff-core/src/main/java/refdiff/core/io/GitHelper.java`), que monta os caminhos:
   * `projects/<projectName>-<commitId.substring(0, 8)>/prev/`
   * `projects/<projectName>-<commitId.substring(0, 8)>/curr/`
3. **Leitura dos Arquivos Modificados**: O método `GitHelper.getSourcesBeforeAndAfterCommitMissingObject` percorre recursivamente (`Files.walk`) as pastas `prev` e `curr`, lê o conteúdo de todos os arquivos `.java` e instancia dois objetos `GitSourceTree` (`filesBefore` e `filesAfter`), agrupados em um `PairBeforeAfter<SourceFileSet>`.
4. **Comparação**: O `CstComparator` constrói a *Code Structure Tree (CST)* das duas versões e aplica heurísticas e similaridade TF-IDF para detectar refatorações (incluindo classes/métodos movidos ou renomeados entre arquivos distintos).

### 2.2. Fluxo no GumTree 2.1.2 (Compara par a par arquivos de mesmo caminho)
1. **Início do Teste**: O teste JUnit `TestAllRefactorings.testAllRefactorings` (`GumTree2.1.2/src-test/org/refactoringminer/test/TestAllRefactorings.java`) instancia o `TestBuilder` e itera sobre os commits esperados.
2. **Leitura de `prev` e `curr`**: Em `GitHistoryRefactoringMinerImpl.detectRefactorings` (`GumTree2.1.2/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java`), a ferramenta percorre `prev/` e `curr/` com `Files.walk` e cria dois mapas (`Map<String, String>`) associando o **caminho relativo do arquivo `.java`** ao seu **conteúdo textual**:
   * `fileAndContentBefore` (arquivos em `prev/`)
   * `fileAndContentAfter` (arquivos em `curr/`)
3. **Pareamento e Diff de AST**: Em `GumTreeDiff.treeDiffFile` (`GumTree2.1.2/src/org/refactoringminer/rm1/GumTreeDiff.java`), é aplicado o filtro `fileContentsBefore.keySet().parallelStream().filter(fileContentsCurrent::containsKey)`:
   * Seleciona apenas os arquivos `.java` que possuem **exatamente o mesmo caminho relativo** em `prev/` e em `curr/` (arquivos modificados sem mudança de nome/caminho).
   * Gera a AST do Eclipse JDT (`JdtTreeGenerator`) para as duas versões, calcula o script de edição (`Matchers` + `ActionGenerator`) e analisa operações `UPD` (*Update Value*) nos métodos `treeDiffForVariableRenames` e `treeDiffForTypeChanges`.

### 2.3. Cálculo de Métricas (TP, FP, FN, Precisão e Recall)
Após detectar as refatorações de um `commitId`, o método `handle(commitId, refactorings)` (em `TestBuilderRD.ProjectMatcher.handle` ou `TestBuilder.ProjectMatcher.handle`) normaliza as descrições textuais e as compara com o oráculo (`data.json`):
* **True Positive (TP)**: A refatoração detectada entre `prev` e `curr` consta como verdadeira (`TP`) no oráculo para aquele commit.
* **False Positive (FP)**: A ferramenta reportou uma refatoração que consta como `FP` ou não existe no oráculo.
* **False Negative (FN)**: Uma refatoração verdadeira (`TP`) do oráculo não foi encontrada pela ferramenta.
* Os resultados são salvos em arquivos Protobuf na pasta `Output/<sha1>.txt` e processados por `AnalyseResults`.

---

## 3. Planejamento do Experimento de Refatoração com LLM

Em cada pasta `projects/<Projeto>-<8_digitos_SHA1>/`:
* **`prev/`** representa o código **antes** do commit.
* **`curr/`** representa o código **depois** do commit (refatorado pelo desenvolvedor humano e catalogado no `data.json`).

Dependendo do desenho do seu experimento com LLM, existem duas abordagens possíveis:
1. **Reproduzir a refatoração humana a partir de `prev/`**: Entregar os arquivos de `prev/` à LLM, salvar o código refatorado em `curr/` (fazendo backup do `curr` original) e avaliar se a LLM preservou o comportamento e realizou as mesmas refatorações do oráculo (`prev/ -> curr/`).
2. **Refatorar `curr/` com a LLM e comparar com `prev/`**: Aplicar a LLM sobre os arquivos de `curr/`, testar se o código resultante mantém o funcionamento dos testes unitários e executar o RefactoringMiner entre `prev/` e o novo `curr/` para verificar se as refatorações originais (ou novas refatorações esperadas) continuam válidas.

---

## 4. Como Testar se o Funcionamento Foi Mantido (Testes de Regressão)

**Importante**: As pastas `prev/` e `curr/` dentro de `projects/` contêm **apenas os arquivos `.java` modificados no commit**. Elas não possuem os arquivos de configuração de build (`pom.xml`, `build.gradle`), bibliotecas nem as demais classes inalteradas do sistema. Portanto, para compilar e rodar a suíte de testes JUnit do projeto, é necessário injetar os arquivos de `curr/` no **repositório completo daquele commit**.

### Passo a Passo para Execução dos Testes de Regressão

1. **Identificar a URL do repositório e o SHA1 completo do commit**:
   * Consulte `DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json` buscando pelo prefixo de 8 caracteres do SHA1 presente no nome da pasta (ex.: `53036cec` de `Activiti-53036cec`).
   * O objeto JSON fornece o `"repository"` (ex.: `https://github.com/Activiti/Activiti.git`) e o `"sha1"` completo.
   * Caso precise também do hash do commit pai (`prev`), consulte `RefDiff2x/refdiff-evaluation/data/icse/commitParentCommit.txt`, que mapeia `<sha1_curr>,<sha1_prev>`.

2. **Baixar o snapshot completo do projeto no commit exato**:
   * Em vez de clonar todo o histórico Git, utilize a mesma estratégia de `GitHistoryRefactoringMinerImpl.downloadAndExtractZipFile()`, baixando o `.zip` do commit diretamente do GitHub:
     ```text
     https://github.com/<organizacao>/<repositorio>/archive/<sha1_completo>.zip
     ```

3. **Executar os Testes de Linha de Base (*Baseline*)**:
   * Antes de sobrescrever com o código da LLM, rode os testes no projeto original para confirmar que o commit compila no seu ambiente (segundo a Seção 2.2 do artigo, cerca de 38% dos commits históricos compilam diretamente sem ajustes de dependências antigas).
   * Para projetos **Maven** (`pom.xml`):
     ```powershell
     mvn test -Dtest=NomeDaClasseDeTeste -DfailIfNoTests=false
     ```
   * Para projetos **Gradle** (`build.gradle`):
     ```powershell
     .\gradlew test --tests *NomeDaClasseDeTeste*
     ```
   * **Dica de desempenho**: Verifique quais arquivos `*Test.java` estão dentro de `projects/<Projeto>-<sha8>/curr/` (por exemplo, `AsyncTaskTest.java` e `EmailServiceTaskTest.java` em `Activiti-53036cec`) e filtre a execução apenas para os testes/módulos afetados.

4. **Injetar os arquivos refatorados pela LLM (`curr/`) no projeto completo**:
   * Como a estrutura interna de `projects/<Projeto>-<sha8>/curr/` espelha exatamente os caminhos relativos a partir da raiz do repositório, copie e sobrescreva os arquivos:
     ```powershell
     Copy-Item -Path ".\projects\Activiti-53036cec\curr\*" -Destination "<Caminho_Do_Repositorio_Extraido>" -Recurse -Force
     ```

5. **Reexecutar os Testes Unitários**:
   * Execute novamente o comando `mvn test` ou `.\gradlew test`.
   * Se a compilação for bem-sucedida e os testes passarem, o funcionamento anterior foi mantido sem regressão.

### Script PowerShell Automatizado para Testes de Regressão

```powershell
param(
    [string]$ProjectFolder = "Activiti-53036cec",
    [string]$TestFilter = "AsyncTaskTest,EmailServiceTaskTest" # Opcional: filtra as classes de teste
)

# 1. Busca o commit e a URL do repositório no data.json
$shaPrefix = $ProjectFolder.Split("-")[-1]
$jsonPath = ".\DatasetCharacteristics\RefactoringMiner\src-test\Data\data.json"
$data = Get-Content $jsonPath -Raw | ConvertFrom-Json
$entry = $data | Where-Object { $_.sha1.StartsWith($shaPrefix) } | Select-Object -First 1

if (-not $entry) {
    Write-Error "Commit com prefixo $shaPrefix não encontrado no data.json"
    exit 1
}

$repoUrl = $entry.repository -replace "\.git$", ""
$sha1 = $entry.sha1
$zipUrl = "$repoUrl/archive/$sha1.zip"

# 2. Baixa e extrai o projeto completo em uma pasta temporária de trabalho
$workDir = ".\temp_test_workspace"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null
$zipFile = "$workDir\$ProjectFolder.zip"
$extractDir = "$workDir\$ProjectFolder-full"

if (-not (Test-Path $extractDir)) {
    Write-Host "Baixando snapshot completo de $zipUrl ..."
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipFile
    Expand-Archive -Path $zipFile -DestinationPath $extractDir -Force
}

# Localiza a pasta raiz extraída pelo GitHub (ex: Activiti-<sha1>)
$repoRoot = Get-ChildItem -Path $extractDir -Directory | Select-Object -First 1

# 3. Sobrescreve os arquivos do repositório completo com os arquivos de curr/ (refatorados pela LLM)
$currPath = ".\projects\$ProjectFolder\curr\*"
Write-Host "Copiando arquivos refatorados de $currPath para $($repoRoot.FullName) ..."
Copy-Item -Path $currPath -Destination $repoRoot.FullName -Recurse -Force

# 4. Executa os testes (Maven ou Gradle)
Push-Location $repoRoot.FullName
try {
    if (Test-Path "pom.xml") {
        if ($TestFilter) {
            mvn test -Dtest=$TestFilter -DfailIfNoTests=false
        } else {
            mvn test
        }
    } elseif (Test-Path "build.gradle") {
        if (Test-Path "gradlew.bat") {
            .\gradlew.bat test
        } else {
            gradle test
        }
    }
} finally {
    Pop-Location
}
```

---

## 5. Como Comparar com `prev/` para Verificar se a Refatoração Condiz

Para verificar se as alterações feitas pela LLM em `curr/` correspondem às refatorações esperadas em relação a `prev/`, **não é necessário compilar o código**. O **RefactoringMiner 2.0** (localizado em `DatasetCharacteristics/RefactoringMiner`) possui o leitor `UMLModelASTReader(File rootFolder)` e o comparador `UMLModel.diff()`, que operam diretamente sobre as pastas `prev/` e `curr/`.

### 5.1. Comparando duas pastas (`prev` vs. `curr`) diretamente em Java

```java
import gr.uom.java.xmi.UMLModel;
import gr.uom.java.xmi.UMLModelASTReader;
import gr.uom.java.xmi.diff.UMLModelDiff;
import org.refactoringminer.api.Refactoring;

import java.io.File;
import java.util.List;

public class CompararPrevCurrLLM {
    public static void main(String[] args) throws Exception {
        File prevFolder = new File("D:/ProjetosP/RMinerEvaluationTools/projects/Activiti-53036cec/prev");
        File currFolder = new File("D:/ProjetosP/RMinerEvaluationTools/projects/Activiti-53036cec/curr");

        // 1. Constrói os modelos UML/AST a partir das pastas prev e curr
        UMLModel parentModel = new UMLModelASTReader(prevFolder).getUmlModel();
        UMLModel currentModel = new UMLModelASTReader(currFolder).getUmlModel();

        // 2. Executa o diff entre prev e curr
        UMLModelDiff modelDiff = parentModel.diff(currentModel);
        List<Refactoring> refactoringsDetectadas = modelDiff.getRefactorings();

        // 3. Imprime as refatorações detectadas (mesmo formato textual do data.json)
        for (Refactoring ref : refactoringsDetectadas) {
            System.out.println(ref.getName() + " -> " + ref.toString());
        }
    }
}
```

### 5.2. Avaliação Automática contra o Oráculo (`data.json`)
Ao rodar o detector entre `prev/` e `curr/` e passar a lista de refatorações para o `TestBuilder` (ou `TestBuilderRD`):
* **True Positives (TP)**: Refatorações aplicadas pela LLM que **condizem exatamente** com o gabarito do oráculo (mesmo tipo de refatoração, assinatura e elementos).
* **False Positives (FP) / Unknown (UNK)**: Refatorações adicionais que a LLM realizou além do que estava previsto no commit original.
* **False Negatives (FN)**: Refatorações esperadas no oráculo que deixaram de existir ou mudaram de assinatura após a edição da LLM.

### 5.3. Inspeção de Mapeamento de Instruções (`UMLOperationBodyMapper`)
Além de verificar o tipo e a descrição da refatoração, é possível inspecionar o `UMLOperationBodyMapper` das refatorações de método/variável detectadas:
* `bodyMapper.getMappings()`: Retorna todos os pares de instruções (*statements*) casados entre `prev/` e `curr/`, juntamente com as substituições de nós AST (`getReplacements()`).
* `bodyMapper.getNonMappedLeavesT1()` e `bodyMapper.getNonMappedLeavesT2()`: Retornam instruções de `prev/` que foram removidas ou instruções novas inseridas pela LLM em `curr/` que não casaram com nada do método original — permitindo identificar se a LLM adicionou ou removeu lógica de negócio indevidamente.

