<#
.SYNOPSIS
    Executa testes de regressão (compilação e testes unitários) para validar refatorações (ex: geradas por LLM)
    nos arquivos da pasta projects/<Projeto>-<sha8>/curr (ou prev).

.DESCRIPTION
    1. Localiza a URL do repositório e o SHA1 completo no data.json e commitParentCommit.txt.
    2. Baixa e extrai o snapshot completo do projeto no commit correspondente (em temp_test_workspace/).
    3. Identifica automaticamente os arquivos .java modificados, submódulos afetados e classes de teste (*Test*.java) relacionadas.
    4. (Opcional) Roda o teste de linha de base (Baseline) no código original antes de injetar as alterações.
    5. Injeta os arquivos de curr/ (ou prev/ / pasta customizada da LLM) no repositório completo.
    6. Compila e executa os testes unitários via Maven ou Gradle, gerando um resumo do resultado.

.EXAMPLE
    .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec"
    .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec" -RunBaseline
    .\run_regression_test.ps1 -ProjectFolder "Activiti-53036cec" -CustomSourceDir ".\minha_saida_llm\curr" -TestFilter "AsyncTaskTest"
#>

param(
    [Parameter(Mandatory = $true, HelpMessage = "Nome da pasta dentro de projects/ (ex: Activiti-53036cec)")]
    [string]$ProjectFolder,

    [Parameter(Mandatory = $false, HelpMessage = "Qual subpasta de projects/<ProjectFolder> injetar: 'curr' (padrão) ou 'prev'")]
    [ValidateSet("curr", "prev")]
    [string]$SourceSubfolder = "curr",

    [Parameter(Mandatory = $false, HelpMessage = "Caminho alternativo contendo os arquivos .java refatorados pela LLM")]
    [string]$CustomSourceDir = "",

    [Parameter(Mandatory = $false, HelpMessage = "Qual commit base baixar do GitHub: 'curr' (padrão) ou 'prev'")]
    [ValidateSet("curr", "prev")]
    [string]$BaseCommit = "curr",

    [Parameter(Mandatory = $false, HelpMessage = "Filtro manual de classes de teste (ex: 'AsyncTaskTest,EmailServiceTaskTest')")]
    [string]$TestFilter = "",

    [Parameter(Mandatory = $false, HelpMessage = "Se ativado, executa os testes no commit original antes de injetar os arquivos modificados")]
    [switch]$RunBaseline,

    [Parameter(Mandatory = $false, HelpMessage = "Se ativado, apenas valida se o projeto e os testes compilam (test-compile), sem rodar os testes")]
    [switch]$CompileOnly
)

$ErrorActionPreference = "Stop"
$RepoRootDir = $PSScriptRoot

# Normaliza o nome da pasta caso o usuário passe "projects\Activiti-53036cec"
$ProjectFolderName = Split-Path -Path $ProjectFolder -Leaf
$ProjectDir = Join-Path $RepoRootDir "projects\$ProjectFolderName"

if (-not (Test-Path $ProjectDir)) {
    Write-Error "A pasta do projeto não foi encontrada em: $ProjectDir"
    exit 1
}

# Define a pasta de origem dos arquivos .java que serão testados
if ($CustomSourceDir -ne "") {
    if (-not (Test-Path $CustomSourceDir)) {
        Write-Error "A pasta customizada não foi encontrada: $CustomSourceDir"
        exit 1
    }
    $SourceFilesDir = (Resolve-Path $CustomSourceDir).Path
} else {
    $SourceFilesDir = Join-Path $ProjectDir $SourceSubfolder
    if (-not (Test-Path $SourceFilesDir)) {
        Write-Error "A subpasta '$SourceSubfolder' não foi encontrada em: $ProjectDir"
        exit 1
    }
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " Iniciando Pipeline de Teste de Regressão: $ProjectFolderName" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

# 1. Busca o SHA1 completo e a URL do repositório no data.json
$shaPrefix = $ProjectFolderName.Split("-")[-1]
$repoPrefix = $ProjectFolderName.Substring(0, $ProjectFolderName.Length - $shaPrefix.Length - 1)

$jsonPath = Join-Path $RepoRootDir "DatasetCharacteristics\RefactoringMiner\src-test\Data\data.json"
if (-not (Test-Path $jsonPath)) {
    $jsonPath = Join-Path $RepoRootDir "RefDiff2x\refdiff-evaluation\data\icse\data.json"
}

Write-Host "[1/5] Consultando informações do commit ($shaPrefix) no oráculo..." -ForegroundColor Yellow
$oracleData = Get-Content $jsonPath -Raw | ConvertFrom-Json
$entry = $oracleData | Where-Object {
    $_.sha1.StartsWith($shaPrefix) -and $_.repository -match [regex]::Escape($repoPrefix)
} | Select-Object -First 1

if (-not $entry) {
    $entry = $oracleData | Where-Object { $_.sha1.StartsWith($shaPrefix) } | Select-Object -First 1
}

if (-not $entry) {
    Write-Error "Commit com prefixo '$shaPrefix' não encontrado em $jsonPath"
    exit 1
}

$currSha1 = $entry.sha1
$repoUrl = $entry.repository -replace "\.git$", ""

# Busca o SHA1 do commit pai (prev) em commitParentCommit.txt
$parentMapPath = Join-Path $RepoRootDir "RefDiff2x\refdiff-evaluation\data\icse\commitParentCommit.txt"
$prevSha1 = ""
if (Test-Path $parentMapPath) {
    $parentLine = Get-Content $parentMapPath | Where-Object { $_ -like "$currSha1,*" } | Select-Object -First 1
    if ($parentLine) {
        $prevSha1 = $parentLine.Split(",")[1].Trim()
    }
}

$targetSha1 = if ($BaseCommit -eq "prev" -and $prevSha1 -ne "") { $prevSha1 } else { $currSha1 }
Write-Host "      Repositório : $repoUrl"
Write-Host "      Commit curr : $currSha1"
if ($prevSha1) { Write-Host "      Commit prev : $prevSha1" }
Write-Host "      Base usada  : $BaseCommit ($targetSha1)"
Write-Host "      Arquivos de : $SourceFilesDir"

# 2. Baixa e extrai o snapshot completo do projeto no commit alvo
$workDir = Join-Path $RepoRootDir "temp_test_workspace"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

$zipFile = Join-Path $workDir "$ProjectFolderName-$BaseCommit.zip"
$extractDir = Join-Path $workDir "$ProjectFolderName-$BaseCommit-full"
$cleanBackupDir = Join-Path $workDir "$ProjectFolderName-$BaseCommit-clean-backup"

if (-not (Test-Path $extractDir)) {
    $zipUrl = "$repoUrl/archive/$targetSha1.zip"
    Write-Host "[2/5] Baixando projeto completo do GitHub: $zipUrl ..." -ForegroundColor Yellow
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipFile
    Write-Host "      Extraindo arquivo ZIP..." -ForegroundColor Yellow
    Expand-Archive -Path $zipFile -DestinationPath $extractDir -Force
} else {
    Write-Host "[2/5] Usando projeto completo já extraído em: $extractDir" -ForegroundColor Green
}

$extractedRepoRoot = Get-ChildItem -Path $extractDir -Directory | Select-Object -First 1
if (-not $extractedRepoRoot) {
    Write-Error "Não foi possível localizar o diretório raiz dentro de $extractDir"
    exit 1
}
$FullProjectPath = $extractedRepoRoot.FullName

# 3. Analisa os arquivos modificados e descobre automaticamente testes e submódulos
Write-Host "[3/5] Analisando arquivos .java em $SourceFilesDir ..." -ForegroundColor Yellow
$modifiedJavaFiles = Get-ChildItem -Path $SourceFilesDir -Filter "*.java" -Recurse
Write-Host "      Total de arquivos .java na pasta: $($modifiedJavaFiles.Count)"

# Faz backup dos arquivos originais do repositório completo (ou restaura o backup para garantir estado limpo)
New-Item -ItemType Directory -Force -Path $cleanBackupDir | Out-Null
foreach ($file in $modifiedJavaFiles) {
    $relPath = $file.FullName.Substring($SourceFilesDir.Length).TrimStart('\', '/')
    $repoFilePath = Join-Path $FullProjectPath $relPath
    $backupFilePath = Join-Path $cleanBackupDir $relPath

    if (Test-Path $backupFilePath) {
        # Restaura o arquivo limpo original antes de começar
        Copy-Item -Path $backupFilePath -Destination $repoFilePath -Force
    } elseif (Test-Path $repoFilePath) {
        # Salva cópia limpa do arquivo original na primeira execução
        New-Item -ItemType Directory -Force -Path (Split-Path $backupFilePath -Parent) | Out-Null
        Copy-Item -Path $repoFilePath -Destination $backupFilePath -Force
    }
}

# Descobre classes de teste e submódulos Maven/Gradle afetados
$detectedTests = [System.Collections.Generic.HashSet[string]]::new()
$detectedModules = [System.Collections.Generic.HashSet[string]]::new()

foreach ($file in $modifiedJavaFiles) {
    $relPath = $file.FullName.Substring($SourceFilesDir.Length).TrimStart('\', '/')
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)

    if ($baseName -match "Test$" -or $baseName -match "Tests$" -or $baseName -match "^Test") {
        [void]$detectedTests.Add($baseName)
    } else {
        # Procura no repositório completo se existe um <NomeDaClasse>Test.java correspondente
        $matchingTests = Get-ChildItem -Path $FullProjectPath -Filter "*$baseName*Test*.java" -Recurse -ErrorAction SilentlyContinue
        foreach ($mt in $matchingTests) {
            [void]$detectedTests.Add([System.IO.Path]::GetFileNameWithoutExtension($mt.Name))
        }
    }

    # Identifica o submódulo Maven/Gradle mais próximo do arquivo
    $targetInRepo = Join-Path $FullProjectPath $relPath
    $currParent = Split-Path $targetInRepo -Parent
    while ($currParent -and $currParent.StartsWith($FullProjectPath) -and ($currParent -ne $FullProjectPath)) {
        if ((Test-Path (Join-Path $currParent "pom.xml")) -or (Test-Path (Join-Path $currParent "build.gradle"))) {
            $modRel = $currParent.Substring($FullProjectPath.Length).TrimStart('\', '/').Replace('\', '/')
            if ($modRel -ne "") {
                [void]$detectedModules.Add($modRel)
            }
            break
        }
        $currParent = Split-Path $currParent -Parent
    }
}

if ($TestFilter -eq "" -and $detectedTests.Count -gt 0) {
    $TestFilter = ($detectedTests | Sort-Object) -join ","
    Write-Host "      Testes detectados automaticamente: $TestFilter" -ForegroundColor Green
} elseif ($TestFilter -ne "") {
    Write-Host "      Filtro de testes informado: $TestFilter" -ForegroundColor Green
} else {
    Write-Host "      Nenhum teste específico detectado; executando testes dos módulos afetados." -ForegroundColor Yellow
}

if ($detectedModules.Count -gt 0) {
    Write-Host "      Submódulos afetados: $(($detectedModules | Sort-Object) -join ', ')"
}

# Função auxiliar para garantir que o Maven esteja disponível (baixa versão portátil se não estiver no PATH)
function Get-MavenExecutable {
    param([string]$ProjectDir)
    $mvnw = Join-Path $ProjectDir "mvnw.cmd"
    if (Test-Path $mvnw) {
        return $mvnw
    }
    $sysMvn = Get-Command "mvn" -ErrorAction SilentlyContinue
    if ($sysMvn) {
        return $sysMvn.Source
    }
    $portableMvnDir = Join-Path $workDir ".tools\apache-maven-3.9.6"
    $portableMvnCmd = Join-Path $portableMvnDir "bin\mvn.cmd"
    if (-not (Test-Path $portableMvnCmd)) {
        $mvnZip = Join-Path $workDir ".tools\apache-maven-3.9.6-bin.zip"
        New-Item -ItemType Directory -Force -Path (Split-Path $mvnZip -Parent) | Out-Null
        $mvnUrl = "https://archive.apache.org/dist/maven/maven-3/3.9.6/binaries/apache-maven-3.9.6-bin.zip"
        Write-Host "     Maven não encontrado no PATH. Baixando Maven portátil ($mvnUrl)..." -ForegroundColor Yellow
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $mvnUrl -OutFile $mvnZip
        Expand-Archive -Path $mvnZip -DestinationPath (Split-Path $portableMvnDir -Parent) -Force
    }
    return $portableMvnCmd
}

# Função auxiliar para garantir que o Gradle esteja disponível
function Get-GradleExecutable {
    param([string]$ProjectDir)
    $gradlew = Join-Path $ProjectDir "gradlew.bat"
    if (Test-Path $gradlew) {
        return $gradlew
    }
    $sysGradle = Get-Command "gradle" -ErrorAction SilentlyContinue
    if ($sysGradle) {
        return $sysGradle.Source
    }
    $repoGradlew = Join-Path $RepoRootDir "DatasetCharacteristics\RefactoringMiner\gradlew.bat"
    if (Test-Path $repoGradlew) {
        return $repoGradlew
    }
    return "gradle"
}

# Função auxiliar para executar o build/test no repositório completo
function Invoke-ProjectTests {
    param([string]$StageName)

    Write-Host "`n---> Executando [$StageName] em $FullProjectPath ..." -ForegroundColor Cyan
    Push-Location $FullProjectPath
    $exitCode = 0
    try {
        if (Test-Path "pom.xml") {
            $mvnCmd = Get-MavenExecutable -ProjectDir $FullProjectPath
            $mvnArgs = @()

            if ($detectedModules.Count -gt 0) {
                $modList = ($detectedModules | Sort-Object) -join ","
                $mvnArgs += "-pl", $modList, "-am"
            }

            if ($CompileOnly) {
                $mvnArgs += "test-compile"
            } else {
                $mvnArgs += "test"
                if ($TestFilter -ne "") {
                    $mvnArgs += "-Dtest=$TestFilter"
                    $mvnArgs += "-DfailIfNoTests=false"
                }
            }
            $mvnArgs += "-Drat.skip=true", "-Dcheckstyle.skip=true", "-Denforcer.skip=true", "-Danimal.sniffer.skip=true"

            Write-Host "     Comando: $mvnCmd $($mvnArgs -join ' ')" -ForegroundColor Gray
            & $mvnCmd @mvnArgs | Out-Host
            $exitCode = $LASTEXITCODE
        }
        elseif ((Test-Path "build.gradle") -or (Test-Path "build.gradle.kts")) {
            $gradleCmd = Get-GradleExecutable -ProjectDir $FullProjectPath
            $gradleArgs = @()

            if ($CompileOnly) {
                $gradleArgs += "testClasses"
            } else {
                $gradleArgs += "test"
                if ($TestFilter -ne "") {
                    foreach ($tf in $TestFilter.Split(",")) {
                        $gradleArgs += "--tests", "*$($tf.Trim())*"
                    }
                }
            }
            $gradleArgs += "-x", "checkstyleMain", "-x", "checkstyleTest"

            Write-Host "     Comando: $gradleCmd $($gradleArgs -join ' ')" -ForegroundColor Gray
            & $gradleCmd @gradleArgs | Out-Host
            $exitCode = $LASTEXITCODE
        }
        else {
            Write-Warning "Nenhum pom.xml ou build.gradle encontrado na raiz de $FullProjectPath."
            $exitCode = -1
        }
    }
    finally {
        Pop-Location
    }
    return $exitCode
}

# 4. Executa Baseline (opcional)
$baselineExitCode = $null
if ($RunBaseline) {
    Write-Host "[4/5] Rodando Baseline (antes de injetar arquivos modificados)..." -ForegroundColor Yellow
    $baselineExitCode = Invoke-ProjectTests -StageName "BASELINE (Original)"
} else {
    Write-Host "[4/5] Baseline ignorado (use -RunBaseline caso queira testar o commit original antes)." -ForegroundColor Gray
}

# 5. Injeta os arquivos de curr/ (ou pasta customizada da LLM) e executa os testes
Write-Host "[5/5] Injetando $($modifiedJavaFiles.Count) arquivos de '$SourceFilesDir' no repositório completo..." -ForegroundColor Yellow
foreach ($file in $modifiedJavaFiles) {
    $relPath = $file.FullName.Substring($SourceFilesDir.Length).TrimStart('\', '/')
    $destPath = Join-Path $FullProjectPath $relPath
    New-Item -ItemType Directory -Force -Path (Split-Path $destPath -Parent) | Out-Null
    Copy-Item -Path $file.FullName -Destination $destPath -Force
}

$regressionExitCode = Invoke-ProjectTests -StageName "REGRESSÃO (Com Código Refatorado)"

Write-Host "`n=================================================================" -ForegroundColor Cyan
Write-Host " RESUMO DO TESTE DE REGRESSÃO ($ProjectFolderName)" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan
if ($RunBaseline) {
    $baseStatus = if ($baselineExitCode -eq 0) { "PASSOU (Código 0)" } else { "FALHOU (Código $baselineExitCode)" }
    Write-Host " Baseline (Original)   : $baseStatus"
}
if ($regressionExitCode -eq 0) {
    Write-Host " Código Refatorado     : PASSOU (Código 0) - Funcionamento mantido!" -ForegroundColor Green
} else {
    Write-Host " Código Refatorado     : FALHOU (Código $regressionExitCode) - Verifique os logs acima." -ForegroundColor Red
}
Write-Host "=================================================================" -ForegroundColor Cyan
exit $regressionExitCode

