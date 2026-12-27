#Requires -Version 5.1
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
Write-Host '=== Etat reel de l hyperviseur ===' -ForegroundColor Cyan
Get-CimInstance -ClassName Win32_ComputerSystem | Select-Object HypervisorPresent | Format-List
Write-Host '=== Device Guard / VBS ===' -ForegroundColor Cyan
try {
    Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard |
        Format-List VirtualizationBasedSecurityStatus, SecurityServicesConfigured, SecurityServicesRunning
} catch { Write-Warning "Device Guard : $($_.Exception.Message)" }
Write-Host '=== Extensions CPU ===' -ForegroundColor Cyan
Get-CimInstance -ClassName Win32_Processor |
    Format-List Name, VirtualizationFirmwareEnabled, VMMonitorModeExtensions, SecondLevelAddressTranslationExtensions
Write-Host '=== Fonctionnalites Windows ===' -ForegroundColor Cyan
Get-WindowsOptionalFeature -Online | Where-Object { $_.FeatureName -in @(
    'Microsoft-Hyper-V-All', 'VirtualMachinePlatform', 'HypervisorPlatform',
    'Containers-DisposableClientVM', 'Microsoft-Windows-Subsystem-Linux'
) } | Format-Table FeatureName, State -AutoSize
Write-Host '=== Demarrage Windows ===' -ForegroundColor Cyan
bcdedit.exe /enum '{current}'
if ($LASTEXITCODE -ne 0) { Write-Warning "BCDEdit : code $LASTEXITCODE" }
Write-Host 'HypervisorPresent=False est attendu pour VMware/ESXi imbrique, sous reserve du BIOS et de VMware.'
