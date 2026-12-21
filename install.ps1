#Requires -Version 5.1
<#
.SYNOPSIS
    把本仓库 skills\ 下的所有 Skill 安装到本机各个 AI 工具的 skills 根目录。

.DESCRIPTION
    Skill 的发现规则是"扫描某个根目录下**一层**的 <name>/SKILL.md"。本仓库的 Skill 位于
    skills\ 子目录中，因此把仓库直接 clone 到某个 skills 根目录会多出一层、无法被发现。

    本脚本把目标 skills 根目录下的每个 <name> 建成指向本仓库 skills\<name> 的**目录联接
    （Junction）**，这样 `git pull` 一次，所有已安装的工具同时拿到最新内容。
    用 -Copy 则改为复制副本（不随仓库更新，适合无法创建联接的环境）。

    若本机有 Node.js，更省事的做法是使用跨工具的 skills CLI：
        npx skills add <owner>/<repo>
    它能识别 80+ 个工具并自动落到各自的目录。

.PARAMETER Target
    预置的安装目标，可多选。括号内为全局（用户级）路径：
      dsh       DSH           （$env:DSH_HOME\skills，默认 ~\.dsh\skills）
      claude    Claude Code   （~\.claude\skills）
      agents    通用约定目录  （~\.agents\skills）—— Cline / Codex / Zed / Gemini CLI / Amp 等
      cursor    Cursor        （~\.cursor\skills）
      copilot   GitHub Copilot（~\.copilot\skills）
      windsurf  Windsurf      （~\.codeium\windsurf\skills）
      gemini    Gemini CLI    （~\.gemini\skills）
      opencode  OpenCode      （~\.config\opencode\skills）
      kiro      Kiro CLI      （~\.kiro\skills）
      qwen      Qwen Code     （~\.qwen\skills）
      project   当前工作目录的项目级目录（.\.agents\skills、.\.claude\skills、.\.dsh\skills）
      all       以上全部（不含 project）
    默认 dsh。

.PARAMETER Dest
    额外的自定义目标目录，可多选。每个目录下会创建 <name> 联接或副本。

.PARAMETER Copy
    复制而不是创建联接。复制后仓库更新不会自动生效。

.PARAMETER Force
    目标已存在时先删除再安装。不加此开关时遇到已存在会跳过并给出提示。

.PARAMETER WhatIfTargets
    只打印将要安装到的目标路径，不做任何改动。

.EXAMPLE
    .\install.ps1
    安装到 DSH 的 skills 目录。

.EXAMPLE
    .\install.ps1 -Target all

.EXAMPLE
    .\install.ps1 -Target claude,cursor,agents -Force

.EXAMPLE
    .\install.ps1 -Dest 'D:\my-tool\skills' -Copy
#>
[CmdletBinding()]
param(
    [ValidateSet('dsh', 'claude', 'agents', 'cursor', 'copilot', 'windsurf',
        'gemini', 'opencode', 'kiro', 'qwen', 'project', 'all')]
    [string[]]$Target = @('dsh'),

    [string[]]$Dest = @(),

    [switch]$Copy,

    [switch]$Force,

    [switch]$WhatIfTargets
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSCommandPath
$skillsRoot = Join-Path $repoRoot 'skills'

if (-not (Test-Path -LiteralPath $skillsRoot)) {
    throw "在 $repoRoot 下找不到 skills 目录，请确认本脚本位于仓库根目录。"
}

# 发现本仓库中所有以 <name>\SKILL.md 形式存在的 Skill
$skillDirs = @(Get-ChildItem -LiteralPath $skillsRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') })

if ($skillDirs.Count -eq 0) {
    throw "在 $skillsRoot 下没有找到任何含 SKILL.md 的 Skill 目录。"
}

Write-Host "仓库根目录: $repoRoot" -ForegroundColor Cyan
Write-Host "发现 Skill : $($skillDirs.Name -join ', ')" -ForegroundColor Cyan

# ---- 各工具的 skills 根目录 ----
function Get-DshHome {
    if ($env:DSH_HOME) { return $env:DSH_HOME }
    return (Join-Path $HOME '.dsh')
}

$globalTargets = [ordered]@{
    'dsh'      = (Join-Path (Get-DshHome) 'skills')
    'claude'   = (Join-Path $HOME '.claude\skills')
    'agents'   = (Join-Path $HOME '.agents\skills')
    'cursor'   = (Join-Path $HOME '.cursor\skills')
    'copilot'  = (Join-Path $HOME '.copilot\skills')
    'windsurf' = (Join-Path $HOME '.codeium\windsurf\skills')
    'gemini'   = (Join-Path $HOME '.gemini\skills')
    'opencode' = (Join-Path $HOME '.config\opencode\skills')
    'kiro'     = (Join-Path $HOME '.kiro\skills')
    'qwen'     = (Join-Path $HOME '.qwen\skills')
}

$projectTargets = @(
    (Join-Path (Get-Location).Path '.agents\skills')
    (Join-Path (Get-Location).Path '.claude\skills')
    (Join-Path (Get-Location).Path '.dsh\skills')
)

# ---- 解析目标列表 ----
$targets = New-Object System.Collections.Generic.List[string]

if ($Target -contains 'all') {
    $Target = @($globalTargets.Keys)
}

foreach ($t in $Target) {
    if ($t -eq 'project') {
        foreach ($p in $projectTargets) { $targets.Add($p) }
    }
    elseif ($globalTargets.Contains($t)) {
        $targets.Add($globalTargets[$t])
    }
}

foreach ($d in $Dest) { $targets.Add($d) }

# ---- 去重（大小写不敏感，Windows 路径）----
$seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
$resolved = New-Object System.Collections.Generic.List[string]
foreach ($t in $targets) {
    $full = [System.IO.Path]::GetFullPath($t)
    if ($seen.Add($full)) { $resolved.Add($full) }
}

if ($WhatIfTargets) {
    Write-Host ""
    Write-Host "将要安装到的目标根目录：" -ForegroundColor Yellow
    foreach ($r in $resolved) { Write-Host "  $r" }
    Write-Host ""
    Write-Host "每个目标下将创建：$($skillDirs.Name -join ', ')" -ForegroundColor Yellow
    exit 0
}

# ---- 移除已存在的条目（联接只删链接本身，不递归删除被指向的内容）----
function Remove-ExistingEntry {
    param([string]$Link)

    $item = Get-Item -LiteralPath $Link -Force
    if ($item.LinkType) {
        # 目录联接 / 符号链接：用 rmdir 删除链接本身，避免误删目标内容
        & cmd /c rmdir "$Link" | Out-Null
    }
    else {
        Remove-Item -LiteralPath $Link -Recurse -Force
    }
}

# ---- 逐个目标、逐个 Skill 安装 ----
$ok = 0
$skipped = 0
$failed = 0

foreach ($root in $resolved) {
    Write-Host ""
    Write-Host "目标根目录: $root" -ForegroundColor Yellow

    try {
        if (-not (Test-Path -LiteralPath $root)) {
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Write-Host "  已创建 skills 根目录。" -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Host "  无法创建根目录: $($_.Exception.Message)" -ForegroundColor Red
        $failed += $skillDirs.Count
        continue
    }

    foreach ($skill in $skillDirs) {
        $name = $skill.Name
        $source = $skill.FullName
        $link = Join-Path $root $name

        try {
            if (Test-Path -LiteralPath $link) {
                if (-not $Force) {
                    Write-Host "  [$name] 已存在，跳过（加 -Force 可覆盖）。" -ForegroundColor DarkYellow
                    $skipped++
                    continue
                }
                Remove-ExistingEntry -Link $link
            }

            if ($Copy) {
                Copy-Item -LiteralPath $source -Destination $link -Recurse -Force
                Write-Host "  [$name] 已复制（不随仓库更新）。" -ForegroundColor Green
            }
            else {
                try {
                    New-Item -ItemType Junction -Path $link -Target $source | Out-Null
                    Write-Host "  [$name] 已创建目录联接（git pull 后自动生效）。" -ForegroundColor Green
                }
                catch {
                    Write-Host "  [$name] 创建联接失败（$($_.Exception.Message)），回退为复制。" -ForegroundColor DarkYellow
                    Copy-Item -LiteralPath $source -Destination $link -Recurse -Force
                    Write-Host "  [$name] 已复制（不随仓库更新）。" -ForegroundColor Green
                }
            }

            # 验证：通过安装后的路径能读到 SKILL.md
            if (Test-Path -LiteralPath (Join-Path $link 'SKILL.md')) {
                $ok++
            }
            else {
                Write-Host "  [$name] 验证失败: 安装后读不到 SKILL.md。" -ForegroundColor Red
                $failed++
            }
        }
        catch {
            Write-Host "  [$name] 安装失败: $($_.Exception.Message)" -ForegroundColor Red
            $failed++
        }
    }
}

Write-Host ""
Write-Host "完成: 成功 $ok，跳过 $skipped，失败 $failed。" -ForegroundColor Cyan
Write-Host "提示: 修改 Skill 目录内的文件会由工具的文件监视自动生效；新增或删除 Skill 目录本身才需要重启工具。" -ForegroundColor DarkGray

if ($failed -gt 0) { exit 1 }
