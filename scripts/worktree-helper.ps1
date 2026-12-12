<#
.SYNOPSIS
    Управление изолированными git worktree для параллельных воркеров.
.DESCRIPTION
    Действия:
      - create : создаёт worktree в ../<repo>-wt/<TaskId> на ветке task/<TaskId>
      - list   : показывает активные worktree
      - merge  : вливает ветку task/<TaskId> в TargetBranch (текущую или указанную)
      - remove : удаляет worktree и ветку task/<TaskId> (после merge)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("create", "list", "merge", "remove")]
    [string]$Action,

    [string]$TaskId = "",

    [string]$RepoPath = (Get-Location).Path,

    [string]$BaseBranch = "",

    [string]$TargetBranch = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = (git -C $RepoPath rev-parse --show-toplevel 2>$null)
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($repoRoot)) {
    throw "Путь '$RepoPath' не является git-репозиторием."
}
$repoRoot = $repoRoot.Trim()
$repoName = Split-Path -Leaf $repoRoot
$parentDir = Split-Path -Parent $repoRoot
$wtBase = Join-Path $parentDir "$repoName-wt"

if ($Action -eq "list") {
    git -C $repoRoot worktree list
    exit $LASTEXITCODE
}

if ([string]::IsNullOrWhiteSpace($TaskId)) {
    throw "Для действия '$Action' требуется -TaskId."
}
if ($TaskId -notmatch '^[a-zA-Z0-9._-]+$') {
    throw "Некорректный TaskId '$TaskId': допустимы только буквы, цифры, точка, дефис и подчёркивание."
}

$branchName = "task/$TaskId"
$wtPath = Join-Path $wtBase $TaskId

switch ($Action) {
    "create" {
        if (Test-Path $wtPath) {
            throw "Worktree уже существует: $wtPath"
        }
        if (-not (Test-Path $wtBase)) {
            New-Item -ItemType Directory -Path $wtBase -Force | Out-Null
        }
        if ([string]::IsNullOrWhiteSpace($BaseBranch)) {
            $BaseBranch = (git -C $repoRoot rev-parse --abbrev-ref HEAD).Trim()
        }
        $branchExists = git -C $repoRoot branch --list $branchName
        if ($branchExists) {
            git -C $repoRoot worktree add $wtPath $branchName
        } else {
            git -C $repoRoot worktree add -b $branchName $wtPath $BaseBranch
        }
        if ($LASTEXITCODE -ne 0) { throw "Не удалось создать worktree $wtPath" }
        Write-Host "[worktree] Создан: $wtPath (ветка $branchName от $BaseBranch)"
    }

    "merge" {
        $current = (git -C $repoRoot rev-parse --abbrev-ref HEAD).Trim()
        if (-not [string]::IsNullOrWhiteSpace($TargetBranch) -and $current -ne $TargetBranch) {
            git -C $repoRoot checkout $TargetBranch
            if ($LASTEXITCODE -ne 0) { throw "Не удалось переключиться на $TargetBranch" }
        }
        $dirty = git -C $repoRoot status --porcelain
        if ($dirty) {
            throw "В основном репозитории ($repoRoot) есть незакоммиченные изменения. Закоммитьте или уберите их перед merge."
        }
        git -C $repoRoot merge --no-ff $branchName -m "merge: integrate $branchName"
        if ($LASTEXITCODE -ne 0) { throw "Конфликт или ошибка слияния $branchName" }
        Write-Host "[worktree] Ветка $branchName успешно влита в $(git -C $repoRoot rev-parse --abbrev-ref HEAD)."
    }

    "remove" {
        if (Test-Path $wtPath) {
            git -C $repoRoot worktree remove $wtPath
            if ($LASTEXITCODE -ne 0) { throw "Не удалось удалить worktree $wtPath (возможно, есть незакоммиченные изменения)." }
        }
        $branchExists = git -C $repoRoot branch --list $branchName
        if ($branchExists) {
            git -C $repoRoot branch -d $branchName
            if ($LASTEXITCODE -ne 0) { Write-Warning "Ветка $branchName не удалена флагом -d (не полностью слита)." }
        }
        Write-Host "[worktree] Очищено: $wtPath"
    }
}
