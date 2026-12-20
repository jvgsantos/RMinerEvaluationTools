# Histórico Completo da Conversa

- **ID da Conversa:** `4775651f-5fc4-462b-8913-8d4adc432995`
- **Projeto:** `d:\ProjetosP\RMinerEvaluationTools`

---

## Usuário (2026-11-02T17:07:06Z)

como é realizados os testes nesse das alterações realizadas nos códigos da pasta project, no que as pasta tem curr e prev, como os arquivos modificados

---

## Assistente (2026-11-02T17:09:36Z)

Neste repositório, a pasta `projects/` funciona como um **cache local dos arquivos alterados em cada commit** do oráculo (os 536 commits avaliados no artigo), permitindo rodar os testes de detecção de refatoração sem precisar clonar repositórios inteiros nem executar `git checkout` a cada commit.

---

### 1. Estrutura da pasta `projects/` (`prev` e `curr`)

Cada subpasta dentro de `projects/` segue a convenção `<NomeDoProjeto>-<8_primeiros_digitos_do_SHA1>` (por exemplo, `projects/Activiti-53036cec`). Dentro dela existem dois diretórios:

* **`prev/` (Previous - Commit Pai)**: Contém a estrutura de pacotes e os arquivos `.java` que foram **modificados, removidos ou renomeados**, exatamente como estavam **antes** do commit.
* **`curr/` (Current - Commit Filho)**: Contém a estrutura de pacotes e os arquivos `.java` que foram **modificados, adicionados ou renomeados**, exatamente como ficaram **depois** do commit.

> Como explicado na Seção 1 e Seção 4.1 do artigo do RefactoringMiner 2.0, analisar apenas os arquivos adicionados, removidos e modificados entre duas revisões (em vez do projeto inteiro) reduz drasticamente o tempo de execução e o ruído na combinação de elementos de código.

---

### 2. Como os testes leem e processam `prev` e `curr`

As ferramentas que consomem diretamente a pasta `projects/` nos testes automatizados JUnit são o **RefDiff 2.x** e o **GumTree 2.1.2** (enquanto o RefactoringMiner 1.0 faz o mesmo processo buscando os arquivos modificados/adicionados/removidos em memória via GitHub API em [`GitHistoryRefactoringMinerImpl.populateWithGitHubAPI`](file:///d:/ProjetosP/RMinerEvaluationTools/RefactoringMiner-1.0.0/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L237-L333)).

#### A. Fluxo no RefDiff 2.x (compara conjuntos de arquivos antes/depois)
1. **Início do Teste**: O teste JUnit [`TestAllRefactoringsRD.testAllRefactorings`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/TestAllRefactoringsRD.java#L18-L29) lê o caminho de `projects/` no arquivo `paths.properties`, carrega o oráculo (`data.json`) via [`RefactoringPopulatorRD.feedRefactoringsInstances`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/RefactoringPopulatorRD.java#L85-L91) e dispara [`TestBuilderRD.assertExpectations1`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/TestBuilderRD.java#L99-L114).
2. **Localização de `prev` e `curr`**: Para cada commit do oráculo, [`RefDiff.computeDiffForCommit`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/RefDiff.java#L46-L58) chama [`GitHelper.getSourcesBeforeAndAfterCommit1`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/io/GitHelper.java#L205-L221), que monta os caminhos:
   * `projects/<projectName>-<commitId.substring(0, 8)>/prev/`
   * `projects/<projectName>-<commitId.substring(0, 8)>/curr/`
3. **Leitura dos Arquivos Modificados**: O método [`GitHelper.getSourcesBeforeAndAfterCommitMissingObject`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/io/GitHelper.java#L155-L184) percorre recursivamente (`Files.walk`) as pastas `prev` e `curr`, lê o conteúdo de todos os arquivos `.java` e cria dois objetos [`GitSourceTree`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/io/GitSourceTree.java#L46-L52) (um para `filesBefore` e outro para `filesAfter`), agrupados em um `PairBeforeAfter<SourceFileSet>`.
4. **Comparação**: O `CstComparator` faz o parse de todos os arquivos de `prev` e `curr` para construir a *Code Structure Tree (CST)* das duas versões e aplica as regras de similaridade TF-IDF para detectar refatorações (incluindo movimentações e renomeações entre arquivos diferentes).

#### B. Fluxo no GumTree 2.1.2 (compara par a par arquivos de mesmo caminho)
1. **Início do Teste**: O teste JUnit [`TestAllRefactorings.testAllRefactorings`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src-test/org/refactoringminer/test/TestAllRefactorings.java#L16-L26) instancia o [`TestBuilder`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src-test/org/refactoringminer/test/TestBuilder.java#L130-L185) e percorre os commits esperados do oráculo.
2. **Leitura de `prev` e `curr`**: Em [`GitHistoryRefactoringMinerImpl.detectRefactorings`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L239-L268), a ferramenta percorre `prev/` e `curr/` com `Files.walk` e monta dois mapas (`Map<String, String>`) associando o **caminho relativo do arquivo `.java`** ao seu **conteúdo em texto**:
   * `fileAndContentBefore` (arquivos em `prev/`)
   * `fileAndContentAfter` (arquivos em `curr/`)
3. **Pareamento dos Arquivos Modificados e Diff de AST**: Em [`GumTreeDiff.treeDiffFile`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src/org/refactoringminer/rm1/GumTreeDiff.java#L41-L67), o código faz um filtro (`fileContentsBefore.keySet().parallelStream().filter(fileContentsCurrent::containsKey)`):
   * Ele seleciona apenas os arquivos `.java` que possuem **exatamente o mesmo caminho relativo** em `prev/` e em `curr/` (ou seja, arquivos modificados no local, ignorando arquivos adicionados, removidos ou movidos).
   * Para cada par de arquivos (`before` e `after`), gera a AST do Eclipse JDT (`JdtTreeGenerator`), executa o algoritmo de *tree differencing* do GumTree (`Matchers` + `ActionGenerator`) e analisa operações `UPD` (*Update Value*) nos nós da AST por meio dos métodos [`treeDiffForVariableRenames`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src/org/refactoringminer/rm1/GumTreeDiff.java#L273-L386) e [`treeDiffForTypeChanges`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src/org/refactoringminer/rm1/GumTreeDiff.java#L108-L236).

---

### 3. Como os resultados são avaliados nos testes

Após cada ferramenta detectar as refatorações entre `prev` e `curr` para um determinado `commitId`:

1. O método `handle(commitId, refactorings)` (em [`TestBuilderRD.ProjectMatcher.handle`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/TestBuilderRD.java#L196-L270) ou [`TestBuilder.ProjectMatcher.handle`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src-test/org/refactoringminer/test/TestBuilder.java#L278-L389)) normaliza as strings das refatorações reportadas e as compara com o conjunto esperado carregado do arquivo `data.json` (oráculo):
   * **True Positive (TP)**: A refatoração detectada entre `prev` e `curr` consta como `TP` no oráculo para aquele commit.
   * **False Positive (FP)**: A ferramenta reportou uma refatoração que foi validada como falsa (`FP`) ou não existe no oráculo.
   * **False Negative (FN)**: Uma refatoração verdadeira (`TP`) presente no oráculo para aquele commit não foi encontrada pela ferramenta.
2. Os resultados de cada commit são gravados em formato binário (Protobuf) na pasta `Output/<sha1>.txt`.
3. Por fim, a classe `AnalyseResults` (ex.: [`RefDiff2x/.../AnalyseResults.java`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/src/test/java/refdiff/evaluation/RefDiffVsRMiner/AnalyseResults.java) e [`GumTree2.1.2/.../AnalyseResults.java`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src-test/org/refactoringminer/test/AnalyseResults.java)) lê todos os arquivos da pasta `Output/` e calcula a **Precisão** e o **Recall** por tipo de refatoração.

---

## Usuário (2026-11-02T17:23:54Z)

pretendo refatorar curr usando llm e testar se mantem o funcionamento anterior, e depois comprar com o prev, para verificar se a refatoração condiz, como posso fazer isso?

---

## Assistente (2026-11-02T17:25:28Z)

Para fazer esse pipeline completo, é importante separar o processo em **3 etapas**: (1) entender o papel de `prev` e `curr`, (2) testar se o comportamento foi mantido, e (3) usar o motor do **RefactoringMiner** para comparar as pastas e validar se a refatoração condiz com o oráculo.

---

### 1. Entendendo `prev` vs. `curr` para o seu experimento

Em cada pasta `projects/<Projeto>-<8_digitos_SHA1>/`:
* **`prev/`**: É o código **antes** do commit (estado original).
* **`curr/`**: É o código **depois** do commit (refatorado pelo desenvolvedor humano), cujas refatorações estão validadas no oráculo ([`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json)).

Dependendo do seu objetivo com a LLM, você pode seguir dois desenhos:
1. **Avaliar se a LLM faz a mesma refatoração que o humano**: Você entrega os arquivos de `prev/` para a LLM (ex.: pedindo para aplicar *Extract Method* ou melhorar o código), salva o resultado em uma pasta `llm_curr/`, e depois compara `prev/ -> llm_curr/` com o gabarito `prev/ -> curr/` do `data.json`.
2. **Refatorar `curr/` com a LLM e comparar com `prev/`**: Você entrega `curr/` para a LLM refatorar, salva em `curr_llm/` (ou sobrescreve `curr/`) e executa o detector entre `prev/` e `curr_llm/` para verificar se as refatorações originais (ou novas refatorações esperadas) continuam sendo detectadas sem introduzir mudanças de comportamento.

---

### 2. Como testar se o funcionamento anterior foi mantido (Testes de Regressão)

⚠️ **Detalhe importante sobre a pasta `projects/`**:
As pastas `prev/` e `curr/` guardam **apenas os arquivos `.java` que foram modificados naquele commit**. Elas **não** contêm o restante do projeto (classes não alteradas, `pom.xml`, `build.gradle`, dependências). Portanto, não é possível rodar `mvn test` ou `gradle test` diretamente dentro de `projects/<Projeto>-<SHA1>/curr/`.

Para compilar e rodar os testes unitários após a refatoração da LLM:

1. **Obter a árvore completa do projeto naquele commit**:
   No arquivo [`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json), cada entrada possui a URL do repositório (`repository`) e o hash completo (`sha1`). Você pode:
   * Usar o método já pronto no projeto [`GitHistoryRefactoringMinerImpl.downloadAndExtractZipFile()`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L217-L244), que baixa e extrai o `.zip` exato daquele commit direto do GitHub (`https://github.com/<org>/<repo>/archive/<sha1>.zip`), **ou**
   * Clonar o repositório com [`GitServiceImpl.cloneIfNotExists()`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/util/GitServiceImpl.java#L44-L66) e dar `git checkout <sha1>`.
2. **Injetar os arquivos refatorados pela LLM**:
   Como o caminho relativo dentro de `curr/` (ex.: `modules/activiti-engine/src/main/java/.../ MinhaClasse.java`) é idêntico ao caminho na raiz do repositório, basta copiar os arquivos `.java` gerados pela LLM sobrescrevendo os arquivos correspondentes no repositório completo.
3. **Executar os testes unitários**:
   * Execute `mvn test` ou `./gradlew test` na raiz do repositório completo.
   * **Dica de velocidade**: Como muitos commits em `projects/` já incluem as classes de teste pertinentes (ex.: `AsyncTaskTest.java`), você pode rodar apenas os testes do módulo/classe afetada (`mvn test -Dtest=NomeDoTeste`).
   * *Nota do artigo (Seção 2.2)*: Cerca de 38% dos commits históricos compilam de primeira devido a dependências antigas. Filtre seu experimento para os commits do oráculo cujo build passa no estado original antes de aplicar a LLM.

---

### 3. Como comparar com `prev/` para verificar se a refatoração condiz

Para comparar os arquivos modificados entre `prev/` e `curr/` (modificado pela LLM), **você não precisa compilar o projeto**. O **RefactoringMiner 2.0** (presente em [`DatasetCharacteristics/RefactoringMiner`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner)) analisa o código-fonte puro via AST e já possui suporte nativo para comparar duas pastas locais por meio de [`UMLModelASTReader(File rootFolder)`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/UMLModelASTReader.java#L83-L85) e [`UMLModel.diff()`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/UMLModel.java#L110-L115).

#### Opção A: Comparar duas pastas (`prev` vs. `curr`) diretamente em Java
Você pode criar um teste ou classe utilitária dentro de `DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/` usando [`UMLModelASTReader`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/gr/uom/java/xmi/UMLModelASTReader.java#L83-L85):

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
        File currFolder = new File("D:/ProjetosP/RMinerEvaluationTools/projects/Activiti-53036cec/curr"); // ou pasta com saída da LLM

        // 1. Cria os modelos UML/AST a partir das pastas prev e curr
        UMLModel parentModel = new UMLModelASTReader(prevFolder).getUmlModel();
        UMLModel currentModel = new UMLModelASTReader(currFolder).getUmlModel();

        // 2. Executa o diff entre prev e curr
        UMLModelDiff modelDiff = parentModel.diff(currentModel);
        List<Refactoring> refactoringsDetectadas = modelDiff.getRefactorings();

        // 3. Imprime as refatorações detectadas (mesmo formato do data.json)
        for (Refactoring ref : refactoringsDetectadas) {
            System.out.println(ref.getName() + " -> " + ref.toString());
        }
    }
}
```

#### Opção B: Rodar a avaliação automática contra o Oráculo (`data.json`)
Se você substituir os arquivos em `projects/<Projeto>-<SHA1>/curr/` pelos arquivos refatorados pela LLM, você pode adaptar o método [`GitHistoryRefactoringMinerImpl.detectAtCommit()`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L356-L382) (assim como já está feito em [`GumTree2.1.2/.../GitHistoryRefactoringMinerImpl.java`](file:///d:/ProjetosP/RMinerEvaluationTools/GumTree2.1.2/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L239-L268) ou [`RefDiff2x/.../GitHelper.java`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-core/src/main/java/refdiff/core/io/GitHelper.java#L205-L221)) para ler de `projects/` e rodar o [`TestAllRefactorings.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/TestAllRefactorings.java).

O [`TestBuilder`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/TestBuilder.java#L240-L305) fará automaticamente a verificação para cada commit:
* **True Positives (TP)**: Refatorações que a LLM realizou e que **condizem exatamente** com o gabarito do `data.json` (mesmo tipo de refatoração, mesma assinatura e mesmos elementos).
* **False Positives (FP) / Unknown (UNK)**: Refatorações extras que a LLM inventou/aplicou e que não estavam previstas no commit original.
* **False Negatives (FN)**: Refatorações esperadas no commit que deixaram de ser reconhecidas após a alteração da LLM.

#### Opção C: Verificar preservação estrutural em nível de linhas/instruções (`BodyMapper`)
Além de checar o nome da refatoração, o RefactoringMiner permite inspecionar o [`UMLOperationBodyMapper`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/TestBuilder.java#L321-L388) de cada refatoração detectada:
* `bodyMapper.getMappings()`: Retorna os pares de instruções (*statements*) que casaram entre `prev/` e o código da LLM.
* `bodyMapper.getNonMappedLeavesT1()` e `getNonMappedLeavesT2()`: Retornam instruções de `prev/` que foram deletadas ou instruções novas que a LLM adicionou em `curr/` e que **não** fazem parte da refatoração (útil para detectar se a LLM "alucinou" ou removeu lógica de negócio mesmo sem quebrar a compilação).

Se quiser, posso criar para você uma classe de teste pronta neste repositório que lê qualquer pasta `projects/<Projeto>-<SHA1>`, roda o RefactoringMiner 2.0 entre `prev/` e `curr/` e já compara o resultado com o gabarito do `data.json`. Deseja que eu implemente esse script/teste?

---

## Usuário (2026-11-02T19:22:51Z)

gostaria de usar a opção 2. Como testar se o funcionamento anterior foi mantido (Testes de Regressão), como posso usar?

---

## Assistente (2026-11-02T19:23:11Z)

Para executar os **Testes de Regressão** e garantir que o código refatorado pela LLM em `curr/` mantém o funcionamento original, você precisa injetar os arquivos modificados de `curr/` dentro do **repositório completo daquele commit** e rodar a ferramenta de build do projeto (**Maven** ou **Gradle**).

Abaixo está o passo a passo de como fazer isso usando os arquivos que já existem neste repositório.

---

### Passo a Passo do Fluxo de Teste

#### 1. Descobrir a URL e o SHA1 completo do commit
Cada pasta em `projects/` tem o formato `<NomeProjeto>-<8_digitos_SHA1>` (ex.: `Activiti-53036cec`).
As informações completas de todos os 536 commits estão em:
* [`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json): contém `"repository"` (URL do GitHub) e `"sha1"` (hash completo do commit `curr`).
* [`commitParentCommit.txt`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/data/icse/commitParentCommit.txt): contém o par `<sha1_curr>,<sha1_prev>`, caso você também queira baixar a versão `prev`.

#### 2. Baixar o projeto completo naquele commit exato
Em vez de clonar todo o histórico pesado do Git, você pode usar a mesma estratégia do método [`GitHistoryRefactoringMinerImpl.downloadAndExtractZipFile()`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src/org/refactoringminer/rm1/GitHistoryRefactoringMinerImpl.java#L217-L244), que baixa apenas o snapshot `.zip` daquele commit específico direto do GitHub:
```text
https://github.com/<organizacao>/<repositorio>/archive/<sha1_completo>.zip
```
*(Ou, se preferir via Git: `git clone <url>` e depois `git checkout <sha1_completo>`).*

#### 3. Rodar o Teste de Linha de Base (*Baseline*)
Antes de colocar o código da LLM, rode os testes no commit original para garantir que o ambiente compila:
* Se o projeto tiver `pom.xml` (Maven):
  ```powershell
  mvn test-compile
  mvn test -Dtest=NomeDaClasseDeTeste
  ```
* Se o projeto tiver `build.gradle` (Gradle):
  ```powershell
  .\gradlew test --tests *NomeDaClasseDeTeste*
  ```
> **Dica para rodar rápido**: Olhe quais arquivos existem dentro de `projects/<Projeto>-<sha8>/curr/` ou quais classes estão no mesmo pacote das classes modificadas. Por exemplo, em `projects/Activiti-53036cec/curr/`, os módulos alterados são `activiti-bpmn-converter`, `activiti-bpmn-model` e `activiti-engine` (que contém `AsyncTaskTest.java` e `EmailServiceTaskTest.java`). Assim, você pode testar apenas esses módulos/testes em segundos, sem rodar a suíte inteira do repositório.

#### 4. Injetar os arquivos de `curr/` (refatorados pela LLM) no projeto completo
Como a estrutura de pastas dentro de `projects/<Projeto>-<sha8>/curr/` segue exatamente os mesmos caminhos relativos da raiz do repositório original, basta copiar e sobrescrever:
```powershell
Copy-Item -Path ".\projects\Activiti-53036cec\curr\*" -Destination "<Caminho_Do_Projeto_Completo_Extraido>" -Recurse -Force
```

#### 5. Reexecutar os testes unitários
Rode novamente o comando `mvn test` ou `.\gradlew test` do Passo 3:
* **Não compilou**: A LLM quebrou assinaturas, imports ou tipos esperados pelo restante do projeto.
* **Compilou, mas falhou nos testes**: A LLM alterou o comportamento semântico (introduziu regressão).
* **Compilou e passou nos testes**: A refatoração da LLM manteve o funcionamento esperado!

---

### Exemplo de Script Automatizado em PowerShell

Você pode usar um script como o abaixo na raiz `d:\ProjetosP\RMinerEvaluationTools` para automatizar todo esse processo para qualquer pasta dentro de `projects/`:

```powershell
param(
    [string]$ProjectFolder = "Activiti-53036cec",
    [string]$TestFilter = "AsyncTaskTest,EmailServiceTaskTest" # Opcional: filtra os testes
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

### Como combinar isso com a verificação de refatoração (Passo 3 da resposta anterior)

O seu pipeline completo para cada caso de `projects/<Projeto>-<sha8>` ficará assim:
1. **Backup**: Faça uma cópia de `projects/<Projeto>-<sha8>/curr` original (ex.: `curr_humano`).
2. **LLM**: Aplique a LLM e salve os arquivos modificados em `projects/<Projeto>-<sha8>/curr`.
3. **Teste Funcional (Regressão)**: Rode o processo acima para injetar `curr/` no projeto completo e validar se `mvn test` / `gradle test` passa.
4. **Teste de Refatoração**: Rode o **RefactoringMiner** / **RefDiff 2.x** / **GumTree** comparando `prev/` com o novo `curr/` para verificar se a refatoração foi detectada e condiz com o esperado.

Deseja que eu crie esse script ou uma classe Java no repositório já configurada para você executar esses testes?

---

## Usuário (2026-11-02T20:50:04Z)

primeiro, umgere um documento como todas as informações dessa conversa

---

## Assistente (2026-11-02T20:51:46Z)

Gerei o documento completo consolidando todas as informações da nossa conversa:

* **Artefato interativo**: [guia_testes_e_avaliacao_llm.md](file:///C:/Users/julio/.gemini/antigravity/brain/4775651f-5fc4-462b-8913-8d4adc432995/guia_testes_e_avaliacao_llm.md)
* **Arquivo salvo na raiz do projeto**: [GUIA_TESTES_E_LLM.md](file:///d:/ProjetosP/RMinerEvaluationTools/GUIA_TESTES_E_LLM.md)

Como próximo passo, você prefere que eu crie no repositório o script PowerShell de **Testes de Regressão** (que baixa o projeto completo do commit, injeta `curr/` e roda os testes unitários) ou a classe Java de **Comparação `prev` vs. `curr`** com o RefactoringMiner 2.0?

---

## Usuário (2026-11-02T20:52:46Z)

Testes de regressão

---

## Assistente (2026-11-02T20:54:45Z)

Criei o script de automação de testes de regressão na raiz do repositório: [run_regression_test.ps1](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.ps1).

### O que o script faz automaticamente:
1. **Consulta o Oráculo**: Lê o [`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json) e o [`commitParentCommit.txt`](file:///d:/ProjetosP/RMinerEvaluationTools/RefDiff2x/refdiff-evaluation/data/icse/commitParentCommit.txt) a partir do nome da pasta (ex.: `Activiti-53036cec`) para descobrir a URL do GitHub e os hashes completos de `curr` e `prev`.
2. **Baixa o Snapshot Completo**: Faz o download e extração do `.zip` do projeto completo naquele commit para a pasta `temp_test_workspace/` (fazendo cache para não baixar de novo nas próximas execuções).
3. **Backup e Restauração Automática**: Salva uma cópia limpa dos arquivos originais do commit em `temp_test_workspace/<Projeto>-clean-backup/` para que você possa testar várias respostas da LLM sem sujar o repositório extraído.
4. **Detecção Inteligente de Escopo**:
   * Identifica automaticamente quais submódulos Maven/Gradle foram afetados pelos arquivos `.java` de `curr/` (usando `-pl <modulos> -am` no Maven para não precisar compilar módulos não relacionados).
   * Detecta automaticamente classes `*Test.java` modificadas em `curr/` ou busca no repositório completo testes correspondentes às classes alteradas.
5. **Executa Baseline (opcional) + Teste com Código Refatorado**: Injeta os arquivos de `curr/` (ou de uma pasta separada da sua LLM) no projeto completo e roda `mvn test` ou `gradlew test`.

---

### Como usar no PowerShell

1. **Testar a pasta `curr/` de um projeto diretamente**:
   ```powershell
   .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec"
   ```

2. **Rodar primeiro o *Baseline* (código original sem a alteração) e depois o código refatorado para comparar**:
   ```powershell
   .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec" -RunBaseline
   ```

3. **Testar os arquivos gerados pela LLM salvos em outra pasta (sem precisar sobrescrever `projects/.../curr`)**:
   ```powershell
   .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec" -CustomSourceDir "C:\caminho\saida_llm\Activiti-53036cec\curr"
   ```

4. **Apenas validar se o código da LLM compila sem erros (`test-compile`)**:
   ```powershell
   .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec" -CompileOnly
   ```

Deseja que eu crie também o utilitário Java para o **passo seguinte** (comparar `prev/` com o `curr/` refatorado pela LLM usando o RefactoringMiner 2.0 e verificar se bate com as refatorações do `data.json`)?

---

## Usuário (2026-11-02T21:15:20Z)

antes, teste os passos do powershell

---

## Assistente (2026-11-02T21:16:05Z)

Iniciei a verificação das ferramentas instaladas no ambiente (Java e Maven) e aguardo a conclusão do comando para prosseguir com o teste do script PowerShell.

---

## Assistente (2026-11-02T21:19:57Z)

O script iniciou a execução para o projeto `jedis-6c3dde45`: já localizou o commit no `data.json`, baixou e extraiu o repositório completo do GitHub, injetou os 38 arquivos de `curr/` e está baixando o Maven portátil para compilar e executar o `ConnectionTest`. Aguardando a finalização do teste.

---

## Assistente (2026-11-02T21:22:46Z)

Executando o teste unitário `ProtocolTest` com comparação entre o *Baseline* e o código refatorado (`curr/`) em `jedis-6c3dde45`. Aguardando a conclusão.

---

## Assistente (2026-11-02T21:23:19Z)

Os passos do PowerShell foram testados e validados de ponta a ponta!

### Ajustes realizados durante o teste:
1. **Maven Portátil Automático**: Como o comando `mvn` não estava no `PATH` global do Windows, atualizei o [run_regression_test.ps1](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.ps1) ([`Get-MavenExecutable`](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.ps1#L215-L238)) para baixar e configurar automaticamente uma versão portátil do Apache Maven 3.9.6 dentro de `temp_test_workspace/.tools/` na primeira execução.
2. **Atalho `.bat` sem bloqueio de `ExecutionPolicy`**: Como o Windows bloqueia a execução direta de `.ps1` por padrão (`PSSecurityException`), criei também o atalho [run_regression_test.bat](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.bat), que já repassa `-NoProfile -ExecutionPolicy Bypass` automaticamente.
3. **Captura limpa do código de saída (`$LASTEXITCODE`)**: Corrigi o redirecionamento de saída do Maven/Gradle (`| Out-Host`) em [`Invoke-ProjectTests`](file:///d:/ProjetosP/RMinerEvaluationTools/run_regression_test.ps1#L258-L321) para exibir o progresso no console em tempo real e retornar apenas o código numérico de saída.

---

### Resultado da execução de teste (`jedis-6c3dde45`)

Comando executado:
```powershell
.\run_regression_test.bat -ProjectFolder "jedis-6c3dde45" -TestFilter "ProtocolTest" -RunBaseline
```

O que o script executou e validou:
1. Localizou no [`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json) o repositório `https://github.com/xetorthio/jedis` e os hashes completos de `curr` (`6c3dde45e8cbd0c1fa73072fad7610275afc6240`) e `prev` (`a196d3e86e4dd686d4295e40233c42b2bb8d5cb0`).
2. Baixou e extraiu o repositório completo em `temp_test_workspace/jedis-6c3dde45-curr-full/`.
3. Fez backup automático dos 38 arquivos originais em `temp_test_workspace/jedis-6c3dde45-curr-clean-backup/`.
4. Executou o **Baseline** (`ProtocolTest`: 9 testes executados, 0 falhas, `BUILD SUCCESS`).
5. Injetou os 38 arquivos de [`projects/jedis-6c3dde45/curr/`](file:///d:/ProjetosP/RMinerEvaluationTools/projects/jedis-6c3dde45/curr) no repositório completo e reexecutou os testes (`Tests run: 9, Failures: 0, Errors: 0`, `BUILD SUCCESS`):
   ```text
   =================================================================
    RESUMO DO TESTE DE REGRESSÃO (jedis-6c3dde45)
   =================================================================
    Baseline (Original)   : PASSOU (Código 0)
    Código Refatorado     : PASSOU (Código 0) - Funcionamento mantido!
   =================================================================
   ```

> **Observação útil**: Alguns projetos (como o `ConnectionTest` completo do `jedis`) possuem testes de integração que tentam conectar em serviços externos locais (ex.: servidor Redis na porta `6379`). Nesses casos, você pode filtrar apenas a classe de teste unitário (como `-TestFilter "ProtocolTest"`) ou métodos específicos (`-TestFilter "ConnectionTest#checkUnkownHost+checkWrongPort"`).

Agora podemos criar o script/classe para o **próximo passo** (comparar `prev/` com o `curr/` refatorado pela LLM usando o RefactoringMiner 2.0 e verificar se a refatoração condiz com o oráculo `data.json`)?

---

## Usuário (2026-11-02T21:47:05Z)

crie um documento com o passo a passo para executar o script

---

## Assistente (2026-11-02T21:48:03Z)

Criei o documento com o passo a passo completo para execução do script de testes de regressão:

* **Artefato interativo**: [passo_a_passo_script_regressao.md](file:///C:/Users/julio/.gemini/antigravity/brain/4775651f-5fc4-462b-8913-8d4adc432995/passo_a_passo_script_regressao.md)
* **Arquivo salvo na raiz do projeto**: [PASSO_A_PASSO_REGRESSAO.md](file:///d:/ProjetosP/RMinerEvaluationTools/PASSO_A_PASSO_REGRESSAO.md)

Deseja que agora eu implemente também o script/classe para a **segunda etapa** (comparar `prev/` com o `curr/` refatorado pela LLM usando o RefactoringMiner 2.0 e verificar automaticamente se a refatoração condiz com o `data.json`)?

---

## Usuário (2026-11-02T23:01:16Z)

sim, implemente

---

## Assistente (2026-11-02T23:02:19Z)

Verificando os arquivos de build dos módulos do RefactoringMiner no repositório e aguardando a conclusão da listagem.

---

## Assistente (2026-11-02T23:09:35Z)

Compilando o RefactoringMiner 2.0 via Gradle (primeira execução) e rodando a verificação de refatorações entre `prev/` e `curr/` para `Activiti-53036cec`. Aguardando a conclusão.

---

## Assistente (2026-11-02T23:11:09Z)

Compilando o RefactoringMiner 2.0 com as dependências compatíveis com o Java 11 e executando a análise de refatoração em `Activiti-53036cec`. Aguardando a conclusão.

---

## Assistente (2026-11-02T23:13:31Z)

Iniciei a compilação e execução do verificador de refatoração (`run_refactoring_check.bat`) no exemplo `Activiti-53036cec`. Aguardando a conclusão da tarefa em segundo plano.

---

## Assistente (2026-11-02T23:14:54Z)

Atualizei as dependências do Eclipse Equinox/Core Runtime no [`build.gradle`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/build.gradle) para as versões compatíveis com `org.eclipse.jdt.core:3.16.0` e iniciei novamente a execução do `run_refactoring_check.bat`. Aguardando a conclusão.

---

## Assistente (2026-11-02T23:16:08Z)

A implementação e os testes do verificador de refatoração com o **RefactoringMiner 2.0** foram concluídos com sucesso.

### Arquivos Implementados e Atualizados

1. **[`CompareProjectFoldersLLM.java`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/org/refactoringminer/test/CompareProjectFoldersLLM.java)**:
   * Lê diretamente os arquivos `.java` das pastas `prev/` e `curr/` (ou uma pasta customizada com o código gerado pela LLM), constrói os modelos AST/UML (`UMLModelASTReader`) e executa `parentModel.diff(currentModel)`.
   * Exibe todas as refatorações detectadas e o resumo do mapeamento de instruções (`UMLOperationBodyMapper`) para operações extraídas, movidas, renomeadas ou *inlined*.
   * Cruza automaticamente as refatorações detectadas com o gabarito do commit no oráculo ([`data.json`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/src-test/Data/data.json)), reportando **TP** (confirmadas), **FN** (faltantes), **Extras/Divergentes**, **Precisão** e **Recall**.
2. **[`run_refactoring_check.ps1`](file:///d:/ProjetosP/RMinerEvaluationTools/run_refactoring_check.ps1) e [`run_refactoring_check.bat`](file:///d:/ProjetosP/RMinerEvaluationTools/run_refactoring_check.bat)**:
   * Compila automaticamente o RefactoringMiner 2.0 via Gradle quando necessário e executa `CompareProjectFoldersLLM`.
3. **[`build.gradle`](file:///d:/ProjetosP/RMinerEvaluationTools/DatasetCharacteristics/RefactoringMiner/build.gradle)**:
   * Configurado com as bibliotecas locais do Eclipse JDT/Equinox compatíveis com Java 11 e `gradle-wrapper.jar` restaurado.
4. **Documentação atualizada**:
   * [`PASSO_A_PASSO_REGRESSAO.md`](file:///d:/ProjetosP/RMinerEvaluationTools/PASSO_A_PASSO_REGRESSAO.md) e o artefato [`passo_a_passo_script_regressao.md`](file:///C:/Users/julio/.gemini/antigravity/brain/4775651f-5fc4-462b-8913-8d4adc432995/passo_a_passo_script_regressao.md) agora incluem a **Seção 5** com instruções de uso do `run_refactoring_check.bat`.

---

### Como Executar

* **Comparar `prev/` e `curr/` na própria pasta `projects/<Projeto>-<sha8>`:**
  ```powershell
  .\run_refactoring_check.bat -ProjectFolder "Activiti-53036cec"
  .\run_refactoring_check.bat -ProjectFolder "jedis-6c3dde45"
  ```
* **Comparar `prev/` com uma pasta externa contendo o código refatorado pela LLM:**
  ```powershell
  .\run_refactoring_check.bat -ProjectFolder "jedis-6c3dde45" -CustomCurrDir "D:\minhas_refatoracoes_llm\jedis-6c3dde45\curr"
  ```

### Resultados dos Testes Realizados

* **`Activiti-53036cec`**: Detectou todas as **12/12** refatorações esperadas no oráculo (`Pull Up Attribute` e `Pull Up Method`, com mapeamento de instruções `1 casadas | 0 nao mapeadas`) — **Precisão: 100,0% | Recall: 100,0%**.
* **`jedis-6c3dde45`**: Detectou todas as **30/30** refatorações esperadas no oráculo (`Move Class` e `Change Parameter Type`) — **Precisão: 100,0% | Recall: 100,0%**.

---

## Usuário (2026-11-03T01:24:11Z)

salve essa conversa e todos os arquivos gerados por ela na pasta Docs

---

