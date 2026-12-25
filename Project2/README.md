# TP : audit de sécurité d'un Active Directory avec PingCastle

Monter un domaine Active Directory de labo, y introduire volontairement des failles, les détecter avec PingCastle, puis les corriger et mesurer la différence.

> **À faire uniquement dans une VM de labo.** Ce TP affaiblit volontairement la sécurité du domaine. Ne lance jamais ces commandes sur un AD réel, et n'audite que des domaines pour lesquels tu as une autorisation.

## Sommaire

1. [Prérequis](#1-prérequis)
2. [Préparer le serveur](#2-préparer-le-serveur)
3. [Télécharger PingCastle](#3-télécharger-pingcastle)
4. [Créer le domaine](#4-créer-le-domaine)
5. [Introduire les failles](#5-introduire-les-failles)
6. [Lancer l'audit](#6-lancer-laudit)
7. [Analyser le rapport](#7-analyser-le-rapport)
8. [Corriger](#8-corriger)
9. [Refaire l'audit](#9-refaire-laudit)
10. [Rendu attendu](#10-rendu-attendu)
11. [Dépannage](#11-dépannage)

## 1. Prérequis

| Élément | Valeur |
|---|---|
| Hyperviseur | VMware Workstation (ou équivalent) |
| OS | Windows Server 2022, installation **Core** (ISO d'évaluation sur le site de Microsoft) |
| Ressources conseillées | 2 vCPU, 4 Go de RAM, 60 Go de disque |
| Réseau | NAT pour l'installation, puis Host-only |
| Domaine | `cybercorp.local` |
| Outil d'audit | PingCastle, version encore supportée |

Toutes les commandes se tapent dans **PowerShell en administrateur** sur le serveur. Si le menu `sconfig` s'affiche à la connexion, choisis l'option 15 pour ouvrir PowerShell.

## 2. Préparer le serveur

Renomme la machine avant de créer le domaine :

```powershell
Rename-Computer -NewName "DC01" -Restart
```

Après le redémarrage, installe le rôle AD DS. Sans lui, la commande de création du domaine n'existe pas.

```powershell
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
```

## 3. Télécharger PingCastle

Fais-le maintenant, tant que la VM a accès à Internet. Ces commandes récupèrent la dernière version publiée, car les anciennes refusent de démarrer après leur date de fin de support.

```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$release = Invoke-RestMethod "https://api.github.com/repos/netwrix/pingcastle/releases/latest"
$asset   = $release.assets | Where-Object name -like "PingCastle*.zip" | Select-Object -First 1
$asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile "C:\PingCastle.zip" -UseBasicParsing
Expand-Archive -Path "C:\PingCastle.zip" -DestinationPath "C:\PingCastle"
```

Ensuite :

1. Passe la carte réseau de la VM en **Host-only** dans VMware.
2. Fixe l'adresse IP du serveur avec `sconfig` (paramètres réseau), dans la plage du réseau Host-only.
3. Prends un **snapshot** nommé `avant-domaine`.

## 4. Créer le domaine

```powershell
Install-ADDSForest -DomainName "cybercorp.local" -InstallDns -Force
```

Le mot de passe demandé (`SafeModeAdministratorPassword`) est celui du mode de restauration de l'annuaire. Note-le. Le serveur redémarre tout seul à la fin.

Vérifie que le domaine répond :

```powershell
Get-ADDomain
```

Tu dois voir `DNSRoot : cybercorp.local` et `NetBIOSName : CYBERCORP`.

**Snapshot conseillé : `domaine-propre`.** Tu peux aussi lancer un premier audit ici (étape 6) pour connaître le score du domaine avant les failles.

## 5. Introduire les failles

### 5.1 Utilisateurs avec mot de passe faible, sans expiration

```powershell
$pwd123 = ConvertTo-SecureString "Password123" -AsPlainText -Force
"user1", "user2", "user3", "it_admin" | ForEach-Object {
    New-ADUser -Name $_ -SamAccountName $_ -AccountPassword $pwd123 -Enabled $true -PasswordNeverExpires $true
}
```

### 5.2 Utilisateur standard dans les admins du domaine

```powershell
Add-ADGroupMember -Identity "Admins du domaine" -Members "user1"
```

### 5.3 Partage réseau ouvert à tous

```powershell
New-Item -Path "C:\Public" -ItemType Directory
New-SmbShare -Name "Public" -Path "C:\Public" -FullAccess "Tout le monde"
```

> **Windows en anglais ?** Remplace `Admins du domaine` par `Domain Admins`, et `Tout le monde` par `Everyone`, ici et à l'étape 8.

### 5.4 Politique de mot de passe faible

```powershell
Set-ADDefaultDomainPasswordPolicy -Identity "cybercorp.local" -MinPasswordLength 6 -ComplexityEnabled $false -MaxPasswordAge 0
```

### 5.5 Vérifier

```powershell
Get-ADUser -Filter 'PasswordNeverExpires -eq $true' | Select-Object Name
Get-ADGroupMember "Admins du domaine" | Select-Object Name
Get-SmbShareAccess -Name "Public"
Get-ADDefaultDomainPasswordPolicy
```

**Snapshot conseillé : `domaine-vulnerable`.**

## 6. Lancer l'audit

En mode interactif :

```powershell
cd C:\PingCastle
.\PingCastle.exe
```

1. Choisis `1-healthcheck`.
2. Valide le domaine `cybercorp.local`.

Ou directement en ligne de commande :

```powershell
.\PingCastle.exe --healthcheck --server cybercorp.local
```

PingCastle crée un rapport HTML (à lire) et un fichier XML (données brutes) dans le dossier courant.

Le mode Core n'a pas de navigateur. Copie le rapport dans le partage pour l'ouvrir depuis ta machine hôte :

```powershell
New-Item -ItemType Directory "C:\Public\avant" -Force
Copy-Item "C:\PingCastle\*cybercorp*.html" "C:\Public\avant\"
```

Puis, sur l'hôte Windows, ouvre `\\<IP-du-serveur>\Public` avec le compte `CYBERCORP\user1`.

## 7. Analyser le rapport

Le score va de 0 à 100, et **plus il est bas, mieux c'est**. Le score global est le **maximum** des quatre indicateurs, pas leur moyenne.

Résultats du TP d'origine (PingCastle 3.5.0.37, mars 2026) :

| Indicateur | Ce qu'il mesure | Score | Règles déclenchées |
|---|---|---|---|
| Stale Objects | Objets utilisateurs et ordinateurs | 46/100 | 11 |
| Privileged Accounts | Comptes administrateurs | 50/100 | 5 |
| Trusts | Relations entre domaines | 0/100 | 0 |
| Anomalies | Points de contrôle de sécurité | 45/100 | 13 |
| **Score global** | | **50/100** | **29** |

Ton score sera sans doute différent selon la version de PingCastle et les mises à jour de Windows.

Problèmes à retrouver et à expliquer :

| Problème | Risque | Niveau | Origine |
|---|---|---|---|
| `user1` dans les admins du domaine | Compromission totale du domaine | Critique | Étape 5.2 |
| NTLMv1/LM autorisé | Interception et rejeu d'identifiants | Critique | Non créé par le TP |
| Compte pouvant avoir un mot de passe vide | Accès non autorisé | Critique | Non créé par le TP |
| Tout utilisateur peut joindre 10 PC au domaine | Élévation de privilèges | Élevé | Valeur par défaut d'AD |
| 4 mots de passe sans expiration | Compromission durable en cas de fuite | Moyen | Étape 5.1 |

Les niveaux viennent du rapport d'origine. À toi de les justifier dans le tien.

## 8. Corriger

Applique les corrections dans cet ordre.

### 8.1 Politique de mot de passe

```powershell
Set-ADDefaultDomainPasswordPolicy -Identity "cybercorp.local" -MinPasswordLength 12 -ComplexityEnabled $true -MaxPasswordAge 90.00:00:00
```

### 8.2 Comptes existants

La nouvelle politique ne change pas les mots de passe déjà en place : il faut les réinitialiser.

```powershell
"user1", "user2", "user3", "it_admin" | ForEach-Object {
    $new = Read-Host "Nouveau mot de passe pour $_" -AsSecureString
    Set-ADAccountPassword -Identity $_ -Reset -NewPassword $new
    Set-ADUser -Identity $_ -PasswordNeverExpires $false
}
```

Cherche ensuite les comptes autorisés à avoir un mot de passe vide :

```powershell
Get-ADUser -Filter 'PasswordNotRequired -eq $true' | Select-Object Name, Enabled
```

Pour chaque compte concerné, après lui avoir donné un mot de passe fort :

```powershell
Set-ADUser -Identity "<compte>" -PasswordNotRequired $false
```

### 8.3 Groupes privilégiés

```powershell
Remove-ADGroupMember -Identity "Admins du domaine" -Members "user1" -Confirm:$false
```

### 8.4 Jonction de machines au domaine

```powershell
Set-ADDomain -Identity "cybercorp.local" -Replace @{"ms-DS-MachineAccountQuota" = "0"}
```

### 8.5 Partage réseau

Remplace l'accès de tous par un groupe précis :

```powershell
New-ADGroup -Name "GRP_Public" -GroupScope Global
Add-ADGroupMember -Identity "GRP_Public" -Members "user1", "user2"
Revoke-SmbShareAccess -Name "Public" -AccountName "Tout le monde" -Force
Grant-SmbShareAccess -Name "Public" -AccountName "CYBERCORP\GRP_Public" -AccessRight Read -Force
```

### 8.6 Désactiver LM et NTLMv1

À faire par GPO avec la console `gpmc.msc`, depuis un poste Windows joint au domaine avec les outils RSAT (la console ne tourne pas sur un serveur Core). Dans une GPO liée au domaine :

`Configuration ordinateur > Stratégies > Paramètres Windows > Paramètres de sécurité > Stratégies locales > Options de sécurité`

Paramètre : **Sécurité réseau : niveau d'authentification LAN Manager**
Valeur : **Envoyer uniquement une réponse NTLMv2. Refuser LM et NTLM**

Pas de deuxième machine ? Cette GPO applique la même valeur par le registre :

```powershell
New-GPO -Name "SEC-NTLMv2" | New-GPLink -Target "DC=cybercorp,DC=local"
Set-GPRegistryValue -Name "SEC-NTLMv2" -Key "HKLM\System\CurrentControlSet\Control\Lsa" -ValueName "LmCompatibilityLevel" -Type DWord -Value 5
gpupdate /force
```

Selon la façon dont PingCastle lit les GPO, il peut continuer à signaler ce point avec la méthode registre. Pour vérifier la valeur appliquée (attendu : `5`) :

```powershell
(Get-ItemProperty "HKLM:\System\CurrentControlSet\Control\Lsa").LmCompatibilityLevel
```

## 9. Refaire l'audit

```powershell
New-Item -ItemType Directory "C:\PingCastle\apres" -Force
cd C:\PingCastle\apres
..\PingCastle.exe --healthcheck --server cybercorp.local
New-Item -ItemType Directory "C:\Public\apres" -Force
Copy-Item "C:\PingCastle\apres\*cybercorp*.html" "C:\Public\apres\"
```

Compare les deux rapports :

| Indicateur | Avant | Après |
|---|---|---|
| Stale Objects | | |
| Privileged Accounts | | |
| Trusts | | |
| Anomalies | | |
| **Score global** | | |

Le score ne tombera pas à 0. PingCastle signale aussi des points non traités ici, comme les sauvegardes, LAPS ou le nombre de contrôleurs de domaine. Explique ceux qui restent.

## 10. Rendu attendu

- [ ] Introduction : contexte, objectif, environnement
- [ ] Captures : création du domaine, `Get-ADDomain`, utilisateurs, partage, politique de mot de passe
- [ ] Captures : lancement et fin de l'audit PingCastle
- [ ] Score global et détail des quatre indicateurs
- [ ] Tableau des vulnérabilités : problème, risque, niveau, correction
- [ ] Corrections appliquées et comparaison avant/après
- [ ] Conclusion

## 11. Dépannage

| Erreur | Cause | Solution |
|---|---|---|
| `Install-ADDSForest` n'est pas reconnu | Rôle AD DS absent | Refaire l'étape 2 |
| `The program is unsupported since...` | Version de PingCastle expirée | Télécharger la dernière version (étape 3) |
| `Windows System Error 1332` sur `New-SmbShare` | `Everyone` utilisé sur un Windows français | Utiliser `Tout le monde` |
| Groupe `Admins du domaine` introuvable | Windows en anglais | Utiliser `Domain Admins` |
| `Get-ADDomain` échoue juste après le redémarrage | Services AD pas encore démarrés | Attendre quelques minutes et réessayer |
| Le téléchargement échoue | VM en Host-only | Repasser en NAT le temps du téléchargement |

## Ressources

- [PingCastle sur GitHub](https://github.com/netwrix/pingcastle)
- [Versions de PingCastle](https://github.com/netwrix/pingcastle/releases)
