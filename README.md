# Exercice Active Directory

Configuration complète d'un domaine Active Directory `laplateforme` avec import automatisé de 17 utilisateurs et création de 15 groupes de sécurité à partir d'un fichier CSV.


## Objectifs

- Installer et configurer Active Directory Domain Services
- Créer le domaine `laplateforme`
- Automatiser la création d'utilisateurs via PowerShell
- Gérer l'appartenance multi-groupes
- Appliquer une politique de sécurité des mots de passe

---

## Étape 1 — Installation du serveur

### Prérequis
- Windows Server 2019 (Desktop Experience)
- Accès administrateur

### Configuration initiale

1. **Installation de Windows Server 2019**
   - Choisir l'installation "Desktop Experience"
   - Compléter l'installation de base

2. **Configuration réseau (IP statique)**
   ```powershell
   # Exemple de configuration IP statique
   New-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress 192.168.1.10 -PrefixLength 24 -DefaultGateway 192.168.1.1
   Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 127.0.0.1
   ```

3. **Renommage du serveur**
   ```powershell
   Rename-Computer -NewName "DC01" -Restart
   ```

4. **Connexion**
   - Utilisateur : `Administrateur`
   - Mot de passe : 

---

## Étape 2 — Création du domaine Active Directory

### Installation du rôle AD DS

1. **Ouvrir PowerShell en administrateur**
   - Clic droit sur PowerShell → "Exécuter en tant qu'administrateur"

2. **Installer le rôle Active Directory**
   ```powershell
   Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools
   ```

3. **Créer le domaine**
   ```powershell
   Install-ADDSForest -DomainName "laplateforme.io" -DomainNetbiosName "LAPLATEFORME" -InstallDns -Force
   ```

   **Paramètres utilisés :**
   - **Nom de domaine** : `laplateforme.io`
   - **Nom NetBIOS** : `LAPLATEFORME`
   - **DNS** : Installé automatiquement
   - **Redémarrage** : Automatique après installation

4. **Après le redémarrage**
   - Connexion avec : `LAPLATEFORME\Administrateur`

---

## Étape 3 — Vérification du domaine

### Vérifier le bon fonctionnement

```powershell
Get-ADDomain
```

**Résultat attendu :**
```
DNSRoot                  : laplateforme.io
NetBIOSName             : LAPLATEFORME
DomainMode              : Windows2016Domain
..
```

Le domaine `laplateforme.io` est correctement créé.

---

## Étape 4 — Préparation des fichiers

### Structure des dossiers

1. **Créer le dossier de travail**
   ```powershell
   New-Item -Path "C:\Users\Administrateur\AD" 
   cd C:\Users\Administrateur\AD
   ```

### Script PowerShell (import_users.ps1)

Voir le fichier `import_users.ps1` fourni dans ce projet.

---

## Étape 5 — Import des utilisateurs et groupes

### Exécution du script

1. **Autoriser l'exécution des scripts** (temporaire)
   ```powershell
   Set-ExecutionPolicy RemoteSigned -Scope Process
   ```

2. **Exécuter le script d'import**
   ```powershell
   cd C:\Users\Administrateur\AD
   .\import_users.ps1
   ```

### Vérifier les groupes créés

```powershell
Get-ADGroup -Filter * | Select-Object Name
```
### Vérifier la politique de mot de passe

```powershell
Get-ADUser -Identity "veronique.vignolo" -Properties PasswordExpired, PasswordNeverExpires, pwdLastSet
```

### Connexion utilisateur

1. **Se déconnecter** de la session administrateur
2. **Se connecter** avec un compte utilisateur :
   - **Domaine** : LAPLATEFORME
   - **Utilisateur** : marina.avaro
   - **Mot de passe** : Azerty_2025!
3. **Changement de mot de passe** : Windows demandera automatiquement de changer le mot de passe


### Problème : "Erreur lors de l'import du CSV"

Vérifier l'encodage du fichier (doit être UTF-8 sans BOM ou ASCII).

### Problème : "L'utilisateur existe déjà"

Le script gère ce cas automatiquement et affiche `[EXISTE]`.
