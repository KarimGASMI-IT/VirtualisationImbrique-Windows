#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [switch]$Apercu,
    [switch]$SansRedemarrage
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Virtualisation-Windows.psm1') -Force -ErrorAction Stop
Invoke-Desactivation -Apercu:$Apercu -SansRedemarrage:$SansRedemarrage
