<#
.SYNOPSIS
    Compara as pastas prev/ e curr/ (ou pasta customizada da LLM) usando o RefactoringMiner 2.0
    e valida se as refatorações detectadas condizem com o gabarito do oráculo (data.json).

.EXAMPLE
    .\run_refactoring_check.bat -ProjectFolder "jedis-6c3dde45"
    .\run_refactoring_check.bat -ProjectFolder "Activiti-53036cec" -CustomCurrDir ".\llm_outputs\Activiti-53036cec"
#>

param(
    [Parameter(Mandatory = $true, HelpMessage = "Nome da pasta dentro de projects/ (ex: jedis-6c3dde45)")]
    [string]$ProjectFolder,

    [Parameter(Mandatory = $false, HelpMessage = "Caminho alternativo para a pasta curr (ex: arquivos refatorados pela LLM)")]
    [string]$CustomCurrDir = "",

    [Parameter(Mandatory = $false, HelpMessage = "Caminho alternativo para a pasta prev")]
    [string]$CustomPrevDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRootDir = $PSScriptRoot
$ProjectFolderName = Split-Path -Path $ProjectFolder -Leaf
$ProjectDir = Join-Path $RepoRootDir "projects\$ProjectFolderName"

$PrevDir = if ($CustomPrevDir -ne "") { (Resolve-Path $CustomPrevDir).Path } else { Join-Path $ProjectDir "prev" }
$CurrDir = if ($CustomCurrDir -ne "") { (Resolve-Path $CustomCurrDir).Path } else { Join-Path $ProjectDir "curr" }
$OracleJson = Join-Path $RepoRootDir "DatasetCharacteristics\RefactoringMiner\src-test\Data\data.json"

if (-not (Test-Path $PrevDir)) {
    Write-Error "Pasta prev não encontrada: $PrevDir"
    exit 1
}
if (-not (Test-Path $CurrDir)) {
    Write-Error "Pasta curr não encontrada: $CurrDir"
    exit 1
}

$RMinerDir = Join-Path $RepoRootDir "DatasetCharacteristics\RefactoringMiner"
$InstallLibDir = Join-Path $RMinerDir "build\install\RefactoringMiner\lib"
$InstalledJarFile = Join-Path $InstallLibDir "RefactoringMiner-1.0.jar"
$MainClassesDir = Join-Path $RMinerDir "build\classes\java\main"
$TargetClassFile = Join-Path $MainClassesDir "org\refactoringminer\test\CompareProjectFoldersLLM.class"
$SourceJavaFile = Join-Path $RMinerDir "src-test\org\refactoringminer\test\CompareProjectFoldersLLM.java"
$BuildGradleFile = Join-Path $RMinerDir "build.gradle"

$NeedsBuild = (-not (Test-Path $InstalledJarFile)) -or (-not (Test-Path $TargetClassFile))
if (-not $NeedsBuild) {
    if ((Get-Item $SourceJavaFile).LastWriteTime -gt (Get-Item $TargetClassFile).LastWriteTime) {
        $NeedsBuild = $true
    }
    if ((Get-Item $BuildGradleFile).LastWriteTime -gt (Get-Item $InstalledJarFile).LastWriteTime) {
        $NeedsBuild = $true
    }
}

# Compila o RefactoringMiner 2.0 na primeira vez (ou se a classe foi atualizada)
if ($NeedsBuild) {
    Write-Host "[Preparação] Compilando RefactoringMiner 2.0 via Gradle..." -ForegroundColor Yellow
    Push-Location $RMinerDir
    try {
        & .\gradlew.bat installDist --no-daemon | Out-Host
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Falha ao compilar o RefactoringMiner 2.0."
            exit $LASTEXITCODE
        }
        if (Test-Path $InstalledJarFile) {
            (Get-Item $InstalledJarFile).LastWriteTime = Get-Date
        }
    }
    finally {
        Pop-Location
    }
}

$classpath = "$MainClassesDir;$InstallLibDir\*"
& java -cp $classpath org.refactoringminer.test.CompareProjectFoldersLLM $ProjectFolderName $PrevDir $CurrDir $OracleJson | Out-Host
exit $LASTEXITCODE

