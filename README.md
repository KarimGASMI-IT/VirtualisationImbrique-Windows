# Virtualisation imbriquée sous Windows

**Hyper-V · VMware Workstation · ESXi · PowerShell**

Ce projet propose des scripts PowerShell pour préparer un PC de laboratoire Windows à la virtualisation imbriquée et gérer les fonctionnalités Windows susceptibles d'empêcher VMware Workstation d'accéder aux extensions matérielles de virtualisation.

L'objectif est de faciliter le déploiement d'environnements de test, notamment **VMware ESXi dans une machine virtuelle VMware Workstation**, tout en permettant de diagnostiquer l'état de Windows et de restaurer les paramètres précédemment modifiés.

## Contexte du projet

En mettant en place un environnement ESXi imbriqué, j'ai rencontré l'erreur suivante dans VMware Workstation :

> Virtualized Intel VT-x/EPT is not supported on this platform.

Une première version du script désactivait Hyper-V, les fonctionnalités Windows associées et les principales protections utilisant la virtualisation. Lors d'un test sur un autre ordinateur sous Windows 11, cette procédure n'a toutefois pas suffi.

Le diagnostic a révélé que, malgré le paramètre de démarrage `hypervisorlaunchtype off`, l'hyperviseur Windows et VBS restaient actifs.

| Indicateur | Avant le dépannage | Après le dépannage |
|---|---|---|
| `hypervisorlaunchtype` | `Off` | — |
| `VirtualizationBasedSecurityStatus` | `2` (actif) | — |
| `HypervisorPresent` | `True` | `False` |

L'application de réglages complémentaires ciblant les stratégies Device Guard, VBS et le mode sécurisé virtuel a permis d'obtenir `HypervisorPresent : False`. Plusieurs modifications ayant été appliquées ensemble, le réglage déterminant n'a pas été isolé avec certitude.

Ce retour d'expérience a motivé la création d'une V2 plus complète, réversible et documentée.

## Principe de la virtualisation imbriquée

La virtualisation imbriquée consiste à exécuter un hyperviseur dans une machine virtuelle afin de pouvoir héberger d'autres machines virtuelles à l'intérieur de celle-ci.

```text
Machine physique Windows
└── VMware Workstation
    └── VMware ESXi (machine virtuelle)
        ├── VM Windows
        └── VM Linux
```

La virtualisation matérielle (Intel VT-x/EPT ou AMD-V/RVI) doit rester activée dans le BIOS/UEFI. Le problème traité concerne l'utilisation de ces extensions par l'hyperviseur Windows et les protections de sécurité qui s'appuient sur lui, et non leur désactivation au niveau matériel.

## Versions disponibles

| Version | Description | Documentation |
|---|---|---|
| **V1** | Scripts initiaux d'activation et de désactivation des fonctionnalités de virtualisation Windows. Conservée pour retracer l'évolution du projet. | [Consulter la V1](V1/) |
| **V2** | Version enrichie : diagnostic, sauvegarde, restauration ciblée, aperçu et traitement des stratégies Device Guard. | [Consulter la V2](V2/) |

La **V2 est la version à privilégier pour les nouveaux essais en laboratoire**. Elle doit encore faire l'objet d'une validation d'exécution sous Windows ; le cas de dépannage réussi décrit plus haut concernait le script qui a servi de base à cette évolution.

### Comparaison des versions

| Fonctionnalité | V1 | V2 |
|---|:---:|:---:|
| Gestion de Hyper-V, WSL et Windows Sandbox | Oui | Oui |
| Configuration de VBS, HVCI et Credential Guard | Oui | Oui |
| Paramètre de démarrage `hypervisorlaunchtype` | Oui | Oui |
| Paramètre de démarrage `vsmlaunchtype` | Non | Oui |
| Stratégies de sécurité Device Guard | Non | Oui |
| Configuration de System Guard Secure Launch | Non | Oui |
| Sauvegarde des paramètres avant modification | Non | Oui |
| Restauration ciblée des paramètres sauvegardés | Non | Oui |
| Mode aperçu sans modification | Non | Oui |
| Diagnostic indépendant | Non | Oui |
| Gestion et affichage des erreurs | Limité | Oui |
| Détection de certains verrouillages UEFI | Non | Oui |

## Démarrage rapide — V2

### Prérequis

- Windows 10 ou Windows 11, avec une édition compatible avec les fonctionnalités utilisées.
- Windows PowerShell 5.1 ou supérieur.
- Droits administrateur sur un ordinateur personnel ou de laboratoire non géré, avec l'autorisation de son propriétaire.
- Extensions de virtualisation matérielle activées dans le BIOS/UEFI.
- Possibilité de redémarrer l'ordinateur.

Clonez le dépôt :

```powershell
git clone https://github.com/KarimGASMI-IT/VirtualisationImbrique-Windows.git
cd VirtualisationImbrique-Windows\V2
```

Ouvrez PowerShell **en tant qu'administrateur** dans le dossier `V2`.

### 1. Diagnostiquer

```powershell
.\Diagnostic-Hyper-V.ps1
```

### 2. Afficher les modifications prévues

```powershell
.\Désactivation_Hyper-V.ps1 -Apercu
```

Ce mode n'applique aucune modification de configuration.

### 3. Désactiver les composants concernés

```powershell
.\Désactivation_Hyper-V.ps1
```

Le script sauvegarde les paramètres ciblés avant modification et propose ensuite un redémarrage. Après redémarrage, relancez le diagnostic. Pour le scénario VMware/ESXi imbriqué, le résultat recherché est :

```text
HypervisorPresent
-----------------
False
```

Dans VMware Workstation, vérifiez ensuite que l'option **Virtualize Intel VT-x/EPT or AMD-V/RVI** est activée dans les paramètres processeur de la VM ESXi.

### 4. Restaurer la configuration antérieure

Utilisez le script d'activation pour restaurer une sauvegarde créée par la V2. Vérifiez le chemin de la sauvegarde, particulièrement si plusieurs désactivations ont été effectuées.

```powershell
.\Activation_Hyper-V.ps1 -Apercu
.\Activation_Hyper-V.ps1
```

Pour l'activation d'Hyper-V seul, la sélection d'une sauvegarde précise et les autres options, consultez le [README détaillé de la V2](V2/README.md).

## Tests et qualité

Le script de test vérifie la syntaxe des fichiers PowerShell sans les exécuter ni modifier la configuration système.

Depuis le dossier `V2` :

```powershell
.\tests\Test-Syntax.ps1
```

Retrouvez les éventuelles exécutions automatisées dans l'onglet [Actions](https://github.com/KarimGASMI-IT/VirtualisationImbrique-Windows/actions).

Une vérification syntaxique ne remplace pas un test fonctionnel de désactivation, de redémarrage et de restauration sur une machine Windows de laboratoire.

## Précautions d'utilisation

> **Attention :** ces scripts modifient des fonctionnalités Windows et des protections de sécurité. Ils sont destinés aux machines personnelles et aux environnements de laboratoire autorisés.

- Désactiver VBS, HVCI (intégrité de la mémoire) ou Credential Guard réduit certaines protections de Windows.
- Hyper-V, WSL 2, Docker Desktop et Windows Sandbox peuvent ne plus fonctionner tant que les composants nécessaires sont désactivés.
- La V2 ne désactive pas Microsoft Defender, le TPM, Secure Boot ou BitLocker. Disposez néanmoins de votre clé de récupération BitLocker, le cas échéant.
- N'utilisez pas ces scripts pour contourner les politiques de sécurité d'un poste d'entreprise. Demandez une exception à l'administrateur si nécessaire.
- Certains verrouillages UEFI ou paramètres administrés nécessitent une procédure spécifique ; la V2 ne les contourne pas automatiquement.
- Ne publiez pas les sauvegardes locales : elles contiennent notamment un identifiant de l'installation Windows.

## Documentation officielle

- [Microsoft — Applications de virtualisation et Hyper-V](https://learn.microsoft.com/fr-fr/troubleshoot/windows-client/application-management/virtualization-apps-not-work-with-hyper-v)
- [Microsoft — Configuration de Credential Guard](https://learn.microsoft.com/fr-fr/windows/security/identity-protection/credential-guard/configure)
- [Microsoft — Stratégies Device Guard](https://learn.microsoft.com/fr-fr/windows/client-management/mdm/policy-csp-deviceguard)
- [Microsoft — Options BCDEdit](https://learn.microsoft.com/fr-fr/windows-hardware/drivers/devtest/bcdedit--set)

## Auteur

**Karim GASMI**  
Étudiant en Systèmes, Réseaux & Cloud Computing — ESGI

[Profil GitHub](https://github.com/KarimGASMI-IT)

Ce projet s'inscrit dans une démarche d'apprentissage et de résolution de problèmes liés à l'administration Windows, à la virtualisation et à l'automatisation PowerShell.
