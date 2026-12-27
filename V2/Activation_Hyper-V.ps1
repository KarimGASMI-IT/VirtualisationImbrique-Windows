#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [ValidateSet('Restaurer', 'HyperV')]
    [string]$Mode = 'Restaurer',
    [string]$Sauvegarde,
    [switch]$Apercu,
    [switch]$SansRedemarrage
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Virtualisation-Windows.psm1') -Force -ErrorAction Stop
Invoke-Activation -Mode $Mode -Sauvegarde $Sauvegarde -Apercu:$Apercu -SansRedemarrage:$SansRedemarrage
