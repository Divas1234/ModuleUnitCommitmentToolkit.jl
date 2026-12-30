#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Cross-environment JuliaFormatter launcher for Windows PowerShell (5.1+) and PowerShell 7+.

.DESCRIPTION
    Delegates to formatter/format.jl, which validates and applies formatter/.JuliaFormatter.toml
    across the repository without modifying Project.toml or Manifest.toml.

.EXAMPLE
    .\formatter\format.ps1
    .\formatter\format.ps1 --check
    .\formatter\format.ps1 --verbose src\ test\
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ForwardArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$FormatScript = Join-Path $ScriptDir 'format.jl'

if (-not (Test-Path -LiteralPath $FormatScript -PathType Leaf)) {
    Write-Error "Formatter script not found: $FormatScript"
    exit 2
}

function Resolve-JuliaExecutable {
    if ($env:JULIA_BIN) {
        if (Test-Path -LiteralPath $env:JULIA_BIN -PathType Leaf) {
            return $env:JULIA_BIN
        }
        Write-Error "JULIA_BIN is set but does not exist: $($env:JULIA_BIN)"
        exit 2
    }

    $cmd = Get-Command julia -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) {
        return $cmd.Source
    }

    $candidates = New-Object System.Collections.Generic.List[string]

    if ($env:USERPROFILE) {
        $candidates.Add((Join-Path $env:USERPROFILE '.juliaup\bin\julia.exe'))
    }
    if ($env:HOME) {
        $candidates.Add((Join-Path $env:HOME '.juliaup/bin/julia'))
    }

    foreach ($root in @($env:LOCALAPPDATA, $env:ProgramFiles)) {
        if (-not $root) { continue }
        $searchBases = @(
            (Join-Path $root 'Programs'),
            $root
        )
        foreach ($base in $searchBases) {
            if (-not (Test-Path -LiteralPath $base -PathType Container)) { continue }
            $matches = Get-ChildItem -Path $base -Directory -Filter 'Julia*' -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending
            foreach ($dir in $matches) {
                $candidates.Add((Join-Path $dir.FullName 'bin\julia.exe'))
            }
        }
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }

    return $null
}

$JuliaExe = Resolve-JuliaExecutable
if (-not $JuliaExe) {
    Write-Error "'julia' executable not found in PATH or standard install locations. Install Julia or set `$env:JULIA_BIN."
    exit 127
}

& $JuliaExe $FormatScript @ForwardArgs
exit $LASTEXITCODE
