#Requires -Version 5.1

$script:Features = @(
    'Microsoft-Hyper-V-All'
    'VirtualMachinePlatform'
    'HypervisorPlatform'
    'Containers-DisposableClientVM'
    'Microsoft-Windows-Subsystem-Linux'
)
$dg = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard'
$lsa = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
$script:Settings = @(
    [pscustomobject]@{ Path = $dg; Name = 'EnableVirtualizationBasedSecurity'; Value = 0 }
    [pscustomobject]@{ Path = "$dg\Scenarios\HypervisorEnforcedCodeIntegrity"; Name = 'Enabled'; Value = 0 }
    [pscustomobject]@{ Path = "$dg\Scenarios\CredentialGuard"; Name = 'Enabled'; Value = 0 }
    [pscustomobject]@{ Path = "$dg\Scenarios\SystemGuard"; Name = 'Enabled'; Value = 0 }
    [pscustomobject]@{ Path = $lsa; Name = 'LsaCfgFlags'; Value = 0 }
    [pscustomobject]@{ Path = $policy; Name = 'EnableVirtualizationBasedSecurity'; Value = 0 }
    [pscustomobject]@{ Path = $policy; Name = 'HypervisorEnforcedCodeIntegrity'; Value = 0 }
    [pscustomobject]@{ Path = $policy; Name = 'LsaCfgFlags'; Value = 0 }
    [pscustomobject]@{ Path = $policy; Name = 'ConfigureSystemGuardLaunch'; Value = 2 }
)
$script:BcdNames = @('hypervisorlaunchtype', 'vsmlaunchtype')
$script:BackupRoot = Join-Path $env:LOCALAPPDATA 'VirtualisationImbrique-Windows\Sauvegardes'

function Assert-PosteAutorise {
    $pc = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    $dsreg = & dsregcmd.exe /status 2>$null | Out-String
    if ($pc.PartOfDomain -or $dsreg -match '(?im)^\s*(AzureAdJoined|DomainJoined)\s*:\s*YES\s*$') {
        throw 'Ce poste semble gere par un domaine ou Entra ID. Contactez votre administrateur.'
    }
    Write-Warning 'PC personnel ou lab non gere uniquement. Les protections VBS, HVCI et Credential Guard peuvent etre reduites.'
    Write-Warning 'Si BitLocker ou le chiffrement de l appareil est actif, ayez la cle de recuperation avant de continuer.'
    if ((Read-Host 'Confirmez votre autorisation et souhaitez-vous continuer ? (O/N)') -notmatch '^[Oo]$') {
        throw 'Operation annulee avant modification.'
    }
}

function Assert-AucunVerrouConnu {
    foreach ($path in @(
        'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
        'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
        'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\CredentialGuard'
        'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa'
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard'
    )) {
        if (Test-Path -LiteralPath $path) {
            $p = Get-ItemProperty -LiteralPath $path -ErrorAction Stop
            if ($p.Locked -eq 1 -or $p.LsaCfgFlags -eq 1 -or $p.HypervisorEnforcedCodeIntegrity -eq 1) {
                throw "Verrouillage UEFI configure ou detecte : $path. Aucun contournement automatique."
            }
        }
    }
}

function Get-MachineId {
    (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop).MachineGuid
}

function Invoke-Bcd {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $output = & bcdedit.exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "BCDEdit a echoue (code $LASTEXITCODE) : $($Arguments -join ' ')"
    }
    $output
}

function Get-BcdState {
    $result = Invoke-Bcd -Arguments @('/enum', '{current}') | Out-String
    foreach ($name in $script:BcdNames) {
        $match = [regex]::Match($result, "(?im)^\s*$name\s+(\S+)\s*$")
        if ($match.Success -and $match.Groups[1].Value -notin @('Auto', 'Off')) {
            throw "Valeur BCD inconnue pour ${name} : $($match.Groups[1].Value)"
        }
        [pscustomobject]@{
            Name = $name
            Exists = $match.Success
            Value = $(if ($match.Success) { $match.Groups[1].Value } else { $null })
        }
    }
}

function Get-FeatureState {
    $available = @(Get-WindowsOptionalFeature -Online -ErrorAction Stop)
    foreach ($name in $script:Features) {
        $feature = $available | Where-Object FeatureName -eq $name | Select-Object -First 1
        if ($null -ne $feature -and $feature.State.ToString() -notin @('Enabled', 'Disabled', 'DisabledWithPayloadRemoved')) {
            throw "Etat transitoire ou inconnu pour ${name} : $($feature.State). Redemarrez et recommencez."
        }
        [pscustomobject]@{
            Name = $name
            State = $(if ($null -eq $feature) { 'Absent' } else { $feature.State.ToString() })
        }
    }
}

function Get-RegistryState {
    foreach ($setting in $script:Settings) {
        $key = if (Test-Path -LiteralPath $setting.Path -ErrorAction Stop) { Get-Item -LiteralPath $setting.Path -ErrorAction Stop } else { $null }
        $exists = ($null -ne $key -and $key.GetValueNames() -contains $setting.Name)
        if ($exists -and $key.GetValueKind($setting.Name).ToString() -ne 'DWord') {
            throw "Type de donnees inattendu dans $($setting.Path) : $($setting.Name)."
        }
        [pscustomobject]@{
            Path = $setting.Path
            Name = $setting.Name
            Exists = $exists
            Value = $(if ($exists) { $key.GetValue($setting.Name) } else { $null })
        }
    }
}

function Get-Configuration {
    [pscustomobject]@{
        Schema = 2
        MachineId = Get-MachineId
        Created = (Get-Date).ToString('o')
        Features = @(Get-FeatureState)
        Registry = @(Get-RegistryState)
        Bcd = @(Get-BcdState)
    }
}

function Save-Configuration {
    param([Parameter(Mandatory)]$State, [string]$Label = 'Avant')
    $stamp = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8)
    $folder = Join-Path $script:BackupRoot "$Label-$stamp"
    New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null
    $file = Join-Path $folder 'configuration.json'
    $State | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $file -Encoding UTF8 -ErrorAction Stop
    # Export supplementaire pour diagnostic/reparation manuelle, jamais importe automatiquement.
    Invoke-Bcd -Arguments @('/export', (Join-Path $folder 'bcd.bak')) | Out-Null
    Write-Host "Sauvegarde : $file" -ForegroundColor Cyan
    $file
}

function Get-DerniereSauvegarde {
    if (-not (Test-Path -LiteralPath $script:BackupRoot)) {
        throw 'Aucune sauvegarde V2. Indiquez -Sauvegarde ou utilisez -Mode HyperV.'
    }
    $folder = Get-ChildItem -LiteralPath $script:BackupRoot -Directory -Filter 'AvantDesactivation-*' |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $folder) { throw 'Aucune sauvegarde de desactivation V2 trouvee.' }
    Join-Path $folder.FullName 'configuration.json'
}

function Read-Configuration {
    param([Parameter(Mandatory)][string]$File)
    $state = Get-Content -LiteralPath $File -Raw -ErrorAction Stop | ConvertFrom-Json
    if ($state.Schema -ne 2 -or $state.MachineId -ne (Get-MachineId)) {
        throw 'Sauvegarde incompatible ou provenant d une autre installation Windows.'
    }
    if (@($state.Features).Count -ne $script:Features.Count -or
        @($state.Registry).Count -ne $script:Settings.Count -or
        @($state.Bcd).Count -ne $script:BcdNames.Count) {
        throw 'Sauvegarde incomplete ou invalide.'
    }
    foreach ($name in $script:Features) {
        $item = @($state.Features | Where-Object Name -eq $name)
        if ($item.Count -ne 1 -or $item[0].State -notin @('Enabled','Disabled','DisabledWithPayloadRemoved','Absent')) {
            throw "Fonctionnalite invalide dans la sauvegarde : $name"
        }
    }
    foreach ($setting in $script:Settings) {
        $item = @($state.Registry | Where-Object { $_.Path -eq $setting.Path -and $_.Name -eq $setting.Name })
        if ($item.Count -ne 1 -or $item[0].Exists -isnot [bool] -or
            ($item[0].Exists -and ($item[0].Value -isnot [int] -and $item[0].Value -isnot [long]))) {
            throw "Parametre registre invalide dans la sauvegarde : $($setting.Name)"
        }
        if ($item[0].Exists -and $item[0].Name -in @('LsaCfgFlags', 'HypervisorEnforcedCodeIntegrity') -and $item[0].Value -eq 1) {
            throw 'Sauvegarde contenant un verrouillage UEFI configure. Restauration automatique refusee.'
        }
    }
    foreach ($name in $script:BcdNames) {
        $item = @($state.Bcd | Where-Object Name -eq $name)
        if ($item.Count -ne 1 -or $item[0].Exists -isnot [bool] -or
            ($item[0].Exists -and $item[0].Value -notin @('Auto', 'Off'))) {
            throw "Option BCD invalide dans la sauvegarde : $name"
        }
    }
    $state
}

function Set-RegistryValue {
    param([Parameter(Mandatory)]$Item)
    $keyExists = Test-Path -LiteralPath $Item.Path
    $key = if ($keyExists) { Get-Item -LiteralPath $Item.Path -ErrorAction Stop } else { $null }
    $valueExists = ($null -ne $key -and $key.GetValueNames() -contains $Item.Name)
    if (-not $Item.Exists) {
        if ($valueExists) { Remove-ItemProperty -LiteralPath $Item.Path -Name $Item.Name -ErrorAction Stop }
        return
    }
    if ($valueExists -and $key.GetValueKind($Item.Name).ToString() -eq 'DWord' -and $key.GetValue($Item.Name) -eq $Item.Value) { return }
    if (-not $keyExists) { New-Item -Path $Item.Path -Force -ErrorAction Stop | Out-Null }
    New-ItemProperty -LiteralPath $Item.Path -Name $Item.Name -Value $Item.Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
}

function Set-FeatureValue {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Current)
    if ($Item.State -eq 'Absent') { return }
    if ($Current.State -eq 'Absent') { throw 'Fonctionnalite absente sur cette edition de Windows.' }
    if ($Item.State -eq 'Enabled') {
        if ($Current.State -ne 'Enabled') {
            Enable-WindowsOptionalFeature -Online -FeatureName $Item.Name -All -NoRestart -ErrorAction Stop | Out-Null
        }
    } elseif ($Current.State -eq 'Enabled') {
        Disable-WindowsOptionalFeature -Online -FeatureName $Item.Name -NoRestart -ErrorAction Stop | Out-Null
    }
}

function Set-BcdValue {
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Current)
    if ($Item.Exists) {
        if (-not $Current.Exists -or $Item.Value -ne $Current.Value) {
            Invoke-Bcd -Arguments @('/set', '{current}', $Item.Name, $Item.Value) | Out-Null
        }
    } elseif ($Current.Exists) {
        Invoke-Bcd -Arguments @('/deletevalue', '{current}', $Item.Name) | Out-Null
    }
}

function Invoke-Configuration {
    param([Parameter(Mandatory)]$Cible, [Parameter(Mandatory)]$Actuel)
    $failures = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in $Cible.Features) {
        try {
            $currentState = $Actuel.Features | Where-Object Name -eq $item.Name
            Set-FeatureValue -Item $item -Current $currentState
            Write-Host "[OK] $($item.Name) : $($item.State)" -ForegroundColor Green
        } catch { $failures.Add("$($item.Name) : $($_.Exception.Message)"); Write-Warning $failures[$failures.Count-1] }
    }
    foreach ($item in $Cible.Registry) {
        try {
            Set-RegistryValue -Item $item
            Write-Host "[OK] $($item.Path) / $($item.Name)" -ForegroundColor Green
        } catch { $failures.Add("$($item.Name) : $($_.Exception.Message)"); Write-Warning $failures[$failures.Count-1] }
    }
    foreach ($item in $Cible.Bcd) {
        try {
            $currentState = $Actuel.Bcd | Where-Object Name -eq $item.Name
            Set-BcdValue -Item $item -Current $currentState
            Write-Host "[OK] BCD / $($item.Name)" -ForegroundColor Green
        } catch { $failures.Add("$($item.Name) : $($_.Exception.Message)"); Write-Warning $failures[$failures.Count-1] }
    }
    if ($failures.Count -gt 0) {
        throw "$($failures.Count) operation(s) en echec. Consultez les avertissements. La configuration peut etre partielle ; sauvegarde conservee."
    }
}

function Complete-Operation {
    param([switch]$SansRedemarrage)
    Write-Host 'Configuration terminee sans erreur signalee. Etat effectif a verifier apres redemarrage.' -ForegroundColor Cyan
    if (-not $SansRedemarrage -and (Read-Host 'Redemarrer maintenant ? (O/N)') -match '^[Oo]$') {
        Restart-Computer
    } else {
        Write-Host 'Redemarrez manuellement lorsque vous serez pret.'
    }
}

function Invoke-Desactivation {
    param([switch]$Apercu, [switch]$SansRedemarrage)
    $ErrorActionPreference = 'Stop'
    $before = Get-Configuration
    $target = [pscustomobject]@{
        Features = @($before.Features | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; State = $(if ($_.State -eq 'Enabled') { 'Disabled' } else { $_.State }) }
        })
        Registry = @($script:Settings | ForEach-Object {
            [pscustomobject]@{ Path = $_.Path; Name = $_.Name; Exists = $true; Value = $_.Value }
        })
        Bcd = @($script:BcdNames | ForEach-Object {
            [pscustomobject]@{ Name = $_; Exists = $true; Value = 'Off' }
        })
    }
    if ($Apercu) { $target | ConvertTo-Json -Depth 5; return }
    Assert-PosteAutorise
    Assert-AucunVerrouConnu
    $null = Save-Configuration -State $before -Label 'AvantDesactivation'
    Invoke-Configuration -Cible $target -Actuel $before
    Complete-Operation -SansRedemarrage:$SansRedemarrage
}

function Invoke-Activation {
    param([ValidateSet('Restaurer', 'HyperV')][string]$Mode = 'Restaurer', [string]$Sauvegarde,
        [switch]$Apercu, [switch]$SansRedemarrage)
    $ErrorActionPreference = 'Stop'
    $before = Get-Configuration
    if ($Mode -eq 'Restaurer') {
        if (-not $Sauvegarde) { $Sauvegarde = Get-DerniereSauvegarde }
        $target = Read-Configuration -File $Sauvegarde
        Write-Host "Configuration a restaurer : $Sauvegarde" -ForegroundColor Cyan
        Write-Host 'Verifiez que cette sauvegarde correspond bien au mode souhaite.'
    } else {
        if ($Sauvegarde) { throw '-Sauvegarde est reserve au mode Restaurer.' }
        $hyperV = $before.Features | Where-Object Name -eq 'Microsoft-Hyper-V-All'
        if ($hyperV.State -eq 'Absent') { throw 'Hyper-V complet est absent de cette edition Windows.' }
        $target = [pscustomobject]@{
            Features = @([pscustomobject]@{ Name = 'Microsoft-Hyper-V-All'; State = 'Enabled' })
            Registry = @()
            Bcd = @([pscustomobject]@{ Name = 'hypervisorlaunchtype'; Exists = $true; Value = 'Auto' })
        }
    }
    if ($Apercu) { $target | Select-Object Features,Registry,Bcd | ConvertTo-Json -Depth 5; return }
    Assert-PosteAutorise
    Assert-AucunVerrouConnu
    $null = Save-Configuration -State $before -Label 'AvantActivation'
    Invoke-Configuration -Cible $target -Actuel $before
    Complete-Operation -SansRedemarrage:$SansRedemarrage
}

Export-ModuleMember -Function Invoke-Desactivation, Invoke-Activation
