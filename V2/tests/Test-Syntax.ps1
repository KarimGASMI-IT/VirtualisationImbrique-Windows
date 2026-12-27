#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$files = Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object Extension -in @('.ps1', '.psm1')
$count = 0
foreach ($file in $files) {
    $tokens = $null
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
    foreach ($e in $parseErrors) {
        Write-Warning "$($file.Name):$($e.Extent.StartLineNumber) : $($e.Message)"
        $count++
    }
}
if ($count -gt 0) { throw "$count erreur(s) de syntaxe detectee(s)." }
Write-Host "$($files.Count) fichiers PowerShell parses sans erreur. Aucune modification systeme effectuee."
