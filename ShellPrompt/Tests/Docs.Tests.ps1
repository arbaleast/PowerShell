# Docs.Tests.ps1 - 文档与代码一致性门禁（防漂移）
#
# 目的:
#   把"改代码忘同步文档"从人工记忆变成自动化测试失败:
#     1. AGENTS.md / README.md / docs/**/*.md 中的相对路径链接不断链;
#     2. ShellPrompt.psd1 导出的公开命令全部在 docs/readme/commands.md 中有记录;
#     3. Initialize-Config.ps1 的配置域与 Colors 键与 docs/readme/configuration.md 对齐;
#     4. Get-SshHostStatusPresentation 的状态符号在 tui-dashboard.md / features.md 中对齐。

Describe '文档一致性与防漂移门禁' {

    BeforeAll {
        $script:repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        $script:moduleRoot = Split-Path -Path $PSScriptRoot -Parent
        Import-Module -Name (Join-Path -Path $script:moduleRoot -ChildPath 'ShellPrompt.psd1') -Force -ErrorAction Stop
        $script:mod = Get-Module -Name 'ShellPrompt'
    }

    It 'AGENTS.md / README.md / docs/**/*.md 中所有相对路径链接均有效' {
        $docFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
        foreach ($top in @('AGENTS.md', 'README.md')) {
            $p = Join-Path -Path $script:repoRoot -ChildPath $top
            if (Test-Path -LiteralPath $p) {
                $docFiles.Add([System.IO.FileInfo]::new($p))
            }
        }
        $docsDir = Join-Path -Path $script:repoRoot -ChildPath 'docs'
        if (Test-Path -LiteralPath $docsDir) {
            foreach ($f in (Get-ChildItem -LiteralPath $docsDir -Filter '*.md' -Recurse -File)) {
                $docFiles.Add($f)
            }
        }

        $broken = [System.Collections.Generic.List[string]]::new()
        $linkRegex = [regex]'\[[^\]]+\]\(([^)]+)\)'
        foreach ($file in $docFiles) {
            $inFence = $false
            $lineNo = 0
            foreach ($line in (Get-Content -LiteralPath $file.FullName -Encoding UTF8)) {
                $lineNo++
                if ($line -match '^\s*```') {
                    $inFence = -not $inFence
                    continue
                }
                if ($inFence) { continue }

                foreach ($m in $linkRegex.Matches($line)) {
                    $raw = $m.Groups[1].Value.Trim()
                    if ([string]::IsNullOrWhiteSpace($raw)) { continue }
                    if ($raw -match '^(https?://|mailto:|file://|#)') { continue }

                    $targetPath = ($raw -split '#', 2)[0].Trim()
                    if ([string]::IsNullOrWhiteSpace($targetPath)) { continue }
                    $targetPath = [System.Uri]::UnescapeDataString($targetPath)

                    $resolved = Join-Path -Path $file.DirectoryName -ChildPath $targetPath
                    if (-not (Test-Path -LiteralPath $resolved)) {
                        $rel = [System.IO.Path]::GetRelativePath($script:repoRoot, $file.FullName)
                        $broken.Add(("{0}:{1} -> {2}" -f $rel, $lineNo, $raw))
                    }
                }
            }
        }

        @($broken) | Should -HaveCount 0 -Because ("存在断链: {0}" -f ($broken -join '; '))
    }

    It 'ShellPrompt.psd1 导出的公开命令全部记录在 docs/readme/commands.md' {
        $manifest = Import-PowerShellDataFile -Path (Join-Path -Path $script:moduleRoot -ChildPath 'ShellPrompt.psd1')
        $commandsDoc = Get-Content -LiteralPath (Join-Path -Path $script:repoRoot -ChildPath 'docs/readme/commands.md') -Raw -Encoding UTF8
        foreach ($fn in @($manifest.FunctionsToExport)) {
            $commandsDoc | Should -Match ([regex]::Escape([string]$fn)) -Because "公开命令 $fn 必须记录在 docs/readme/commands.md"
        }
    }

    It 'Initialize-Config 的配置域与 Colors 键全部记录在 docs/readme/configuration.md' {
        $configDoc = Get-Content -LiteralPath (Join-Path -Path $script:repoRoot -ChildPath 'docs/readme/configuration.md') -Raw -Encoding UTF8
        $domains = & $script:mod { @($script:Config.Keys) }
        foreach ($domain in $domains) {
            $configDoc | Should -Match ([regex]::Escape([string]$domain)) -Because "配置域 $domain 必须记录在 docs/readme/configuration.md"
        }
        $colorKeys = & $script:mod { @($script:Config.Colors.Keys) }
        foreach ($key in $colorKeys) {
            $configDoc | Should -Match ([regex]::Escape([string]$key)) -Because "Colors.$key 必须记录在 docs/readme/configuration.md"
        }
    }

    It 'SSH 主机四态符号在 tui-dashboard.md 与 features.md 中对齐' {
        $glyphs = & $script:mod {
            @('Online', 'Offline', 'Failed', 'Unknown') | ForEach-Object {
                (Get-SshHostStatusPresentation -Status $_).StatusGlyph
            } | Select-Object -Unique
        }
        $tuiDoc = Get-Content -LiteralPath (Join-Path -Path $script:repoRoot -ChildPath 'docs/readme/tui-dashboard.md') -Raw -Encoding UTF8
        $featDoc = Get-Content -LiteralPath (Join-Path -Path $script:repoRoot -ChildPath 'docs/readme/features.md') -Raw -Encoding UTF8
        foreach ($g in $glyphs) {
            $tuiDoc | Should -Match ([regex]::Escape([string]$g)) -Because "状态符号 '$g' 必须同步到 docs/readme/tui-dashboard.md"
            $featDoc | Should -Match ([regex]::Escape([string]$g)) -Because "状态符号 '$g' 必须同步到 docs/readme/features.md"
        }
    }
}
