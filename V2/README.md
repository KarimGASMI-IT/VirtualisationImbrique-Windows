# Virtualisation imbriquée sous Windows — Hyper-V / VMware Workstation

Scripts PowerShell pour préparer un PC de laboratoire Windows à la virtualisation imbriquée (par exemple ESXi dans VMware Workstation), puis restaurer sa configuration antérieure.

**V2** — suite à un cas pratique sur Windows 11 : l'hyperviseur Windows restait actif malgré la désactivation de Hyper-V et de VBS dans le Registre. Des réglages supplémentaires, notamment dans les stratégies Device Guard, ont permis d'obtenir `HypervisorPresent : False`. Plusieurs modifications ayant été appliquées ensemble, la cause exacte n'a pas été isolée.

## Prérequis et précautions

- Windows 10 ou 11, PowerShell 5.1 ou supérieur. Exécution en administrateur.
- Processeur compatible et virtualisation matérielle **VT-x/EPT ou AMD-V/RVI activée dans le BIOS/UEFI**.
- Machine personnelle ou de laboratoire **non administrée par une entreprise**, avec l'autorisation de son propriétaire.
- Sauvegardez vos travaux et vérifiez que vous disposez de la clé de récupération BitLocker, le cas échéant.
- La désactivation de VBS, HVCI, Credential Guard et Secure Launch diminue la protection de Windows. WSL 2, Docker Desktop, Hyper-V et Windows Sandbox peuvent ne plus fonctionner. Le script ne supprime pas volontairement les VM ni les distributions Linux.
- Le script ne désactive pas Microsoft Defender, Secure Boot, le TPM ou BitLocker et ne modifie aucune variable EFI. Un verrou UEFI détecté provoque un arrêt. Certains verrouillages ou stratégies administrées peuvent ne pas être détectables par le script.

Pour un poste d'entreprise, demandez une exception à l'administrateur plutôt que de contourner ses stratégies.

## Fichiers

| Fichier | Rôle |
|---|---|
| `Désactivation_Hyper-V.ps1` | Désactive les fonctions et protections dépendant de l'hyperviseur Windows ; sauvegarde la configuration précédente. |
| `Activation_Hyper-V.ps1` | Restaure les valeurs sauvegardées par la V2 ou, sur demande, active uniquement Hyper-V. |
| `Diagnostic-Hyper-V.ps1` | Affiche l'état réel de l'hyperviseur, de VBS, des fonctionnalités et de la configuration de démarrage, sans modification. |
| `Virtualisation-Windows.psm1` | Module commun : sauvegarde, contrôle des paramètres, gestion des erreurs et restauration. |
| `tests/Test-Syntax.ps1` | Vérifie la syntaxe des scripts avec le parseur PowerShell, sans les exécuter. |

Téléchargez ou clonez le dépôt entier : les deux scripts de modification nécessitent le module commun dans le même dossier.

## 1. Diagnostiquer

Ouvrez Windows PowerShell **en tant qu'administrateur**, dans le dossier du dépôt.

```powershell
.\Diagnostic-Hyper-V.ps1
```

| Indicateur | Attendu pour ESXi imbriqué dans VMware, après désactivation |
|---|---|
| `HypervisorPresent` | `False` |
| `VirtualizationBasedSecurityStatus` | `0` (désactivé) |
| `SecurityServicesRunning` | Aucun service actif (valeur `0` ou liste vide) |
| `hypervisorlaunchtype` | `Off` |
| `vsmlaunchtype` | `Off` |
| Virtualisation matérielle | Activée dans le BIOS/UEFI |

Les extensions CPU interrogées par WMI peuvent apparaître indisponibles lorsque l'hyperviseur Windows est actif. Ne désactivez pas VT-x ou AMD-V dans le BIOS.

## 2. Désactiver Hyper-V / VBS

Consultez d'abord les modifications proposées sans rien appliquer :

```powershell
.\Désactivation_Hyper-V.ps1 -Apercu
```

Puis lancez :

```powershell
.\Désactivation_Hyper-V.ps1
```

Le script vous demande de confirmer que la machine est autorisée et non gérée. Il crée ensuite une sauvegarde locale avant toute modification des réglages système, affiche les erreurs éventuelles et propose de redémarrer. Pour différer le redémarrage :

```powershell
.\Désactivation_Hyper-V.ps1 -SansRedemarrage
```

Les fonctionnalités déjà désactivées et celles absentes de l'édition de Windows ne sont pas modifiées. Un état de fonctionnalité en transition entraîne un arrêt avant modification ; redémarrez et réessayez.

### Modifications de la V2

| Élément | Action |
|---|---|
| Hyper-V | Désactive `Microsoft-Hyper-V-All` |
| Plateforme de machine virtuelle | Désactive `VirtualMachinePlatform` |
| Plateforme de l'hyperviseur Windows | Désactive `HypervisorPlatform` |
| Windows Sandbox | Désactive `Containers-DisposableClientVM` |
| WSL | Désactive `Microsoft-Windows-Subsystem-Linux` |
| VBS, HVCI, Credential Guard et System Guard | Configure les valeurs de désactivation dans le Registre système |
| Stratégies de sécurité Device Guard | Configure les valeurs de désactivation dans `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard` |
| Démarrage Windows | Configure `hypervisorlaunchtype off` et `vsmlaunchtype off` |

Les modifications de la branche des stratégies sont des valeurs de Registre locales ; elles ne réécrivent pas les objets de stratégie de groupe ou Intune. Une stratégie administrative peut donc réappliquer les réglages. Ne tentez pas de contourner une stratégie imposée.

Redémarrez et relancez le diagnostic. Dans les paramètres **Processors** de votre VM VMware, activez **Virtualize Intel VT-x/EPT or AMD-V/RVI**.

## 3. Restaurer la configuration précédente

La V2 enregistre avant modification les cinq états de fonctionnalités, les valeurs ciblées du Registre (y compris leur absence), les deux options BCD ciblées et une copie du BCD à des fins de dépannage manuel.

Les sauvegardes se trouvent dans :

```text
%LOCALAPPDATA%\VirtualisationImbrique-Windows\Sauvegardes
```

Par défaut, le script d'activation sélectionne la **dernière sauvegarde effectuée avant une désactivation**. Vérifiez le chemin affiché : si vous avez désactivé plusieurs fois de suite, choisissez explicitement la sauvegarde de la première désactivation pour revenir à l'état initial.

```powershell
.\Activation_Hyper-V.ps1 -Apercu
.\Activation_Hyper-V.ps1
```

Restauration d'une sauvegarde précise :

```powershell
.\Activation_Hyper-V.ps1 -Sauvegarde "C:\Chemin\Vers\configuration.json" -Apercu
.\Activation_Hyper-V.ps1 -Sauvegarde "C:\Chemin\Vers\configuration.json"
```

Le fichier doit appartenir à cette installation Windows. Ne partagez pas les sauvegardes : elles contiennent notamment un identifiant local de la machine. Elles ne doivent pas être commitées dans Git.

La restauration est ciblée : elle ne réimporte pas le BCD complet, ne supprime pas les clés de Registre, et ne retire pas les paquets de fonctionnalités du stockage système. En cas d'échec partiel, la sauvegarde est conservée. Elle ne constitue pas un point de restauration Windows et ne garantit pas une restauration bit à bit.

Les anciennes sauvegardes produites par d'autres scripts ou la V1 ne sont pas prises en charge.

### Activer seulement Hyper-V, sans sauvegarde V2

```powershell
.\Activation_Hyper-V.ps1 -Mode HyperV -Apercu
.\Activation_Hyper-V.ps1 -Mode HyperV
```

Cette option active Hyper-V et son lancement au démarrage. Elle ne réactive pas automatiquement WSL, Sandbox, VBS ou les autres protections. Pour restaurer tous les anciens paramètres, utilisez le mode `Restaurer` avec une sauvegarde V2 valide.

Contrairement à la V1, aucune nouvelle configuration avec verrouillage UEFI de Credential Guard n'est imposée (`LsaCfgFlags = 1`). Les configurations comportant un verrouillage détecté ne sont pas restaurées automatiquement.

## 4. Si l'hyperviseur est toujours actif

1. Vérifiez que Windows a réellement redémarré et relancez `Diagnostic-Hyper-V.ps1`.
2. Consultez `msinfo32` et les paramètres Sécurité de Windows → Sécurité de l'appareil → Isolation du noyau.
3. Vérifiez les stratégies locales ou administrées liées à Device Guard.
4. Si un verrouillage UEFI existe, utilisez la documentation officielle Microsoft et demandez l'autorisation nécessaire. N'effacez pas manuellement de variables EFI et ne désactivez pas le TPM ou Secure Boot pour ce diagnostic.

Une valeur de Registre ou BCD ne prouve pas, à elle seule, que l'hyperviseur est arrêté. Si `HypervisorPresent` reste vrai, l'objectif n'est pas atteint.

## Tests

```powershell
.\tests\Test-Syntax.ps1
```

Ce test analyse la syntaxe uniquement et n'exécute pas les scripts système. Le workflow GitHub Actions le lance sur Windows. Aucun test automatisé ne réalise une désactivation de protections ou ne redémarre la machine.

La version V2 doit encore être validée sur une machine de laboratoire Windows avant d'être considérée comme stable ; l'expérience réussie décrite plus haut portait sur le script de dépannage précédent.

## Documentation officielle

- [Hyper-V et applications de virtualisation tierces](https://learn.microsoft.com/fr-fr/troubleshoot/windows-client/application-management/virtualization-apps-not-work-with-hyper-v)
- [Configurer Credential Guard](https://learn.microsoft.com/fr-fr/windows/security/identity-protection/credential-guard/configure)
- [Stratégies Device Guard](https://learn.microsoft.com/fr-fr/windows/client-management/mdm/policy-csp-deviceguard)
- [BCDEdit /set](https://learn.microsoft.com/fr-fr/windows-hardware/drivers/devtest/bcdedit--set)
- [Configurer le lancement sécurisé de System Guard](https://learn.microsoft.com/fr-fr/windows/security/hardware-security/system-guard/configure)

## Auteur

Karim GASMI — Étudiant en Systèmes, Réseaux & Cloud Computing à l'ESGI.
