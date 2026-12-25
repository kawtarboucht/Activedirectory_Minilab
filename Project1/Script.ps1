
Import-Module ActiveDirectory


$CsvPath = "C:\Users\WD\AD\user.csv"  
$DomainDN = (Get-ADDomain).DistinguishedName


$UsersOU  = "OU=Utilisateurs,$DomainDN"
$GroupsOU = "OU=Groupes,$DomainDN"

$Password = ConvertTo-SecureString "Azerty_2025!" -AsPlainText -Force

Write-Host "Début de l'importation..." -ForegroundColor Cyan


if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$UsersOU'" -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name "Utilisateurs" -Path $DomainDN | Out-Null
}
if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$GroupsOU'" -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name "Groupes" -Path $DomainDN | Out-Null
}

if (-not (Test-Path $CsvPath)) {
    throw "CSV introuvable: $CsvPath"
}

$Users = Import-Csv -Path $CsvPath -Delimiter "," -Encoding UTF8

function Get-UniqueSam {
    param([string]$Prenom, [string]$Nom)

    $base = ("{0}.{1}" -f $Prenom.Substring(0,1), $Nom).ToLower()
    $base = $base -replace "\s",""

    # samAccountName max 20 chars
    if ($base.Length -gt 20) { $base = $base.Substring(0,20) }

    $sam = $base
    $i = 1
    while (Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue) {
        $suffix = $i.ToString()
        $trimLen = [Math]::Min(20 - $suffix.Length, $base.Length)
        $sam = $base.Substring(0,$trimLen) + $suffix
        $i++
    }
    return $sam
}

foreach ($Line in $Users) {

    # ===== A) Lire nom/prenom (avec ou sans accent) =====
    $Nom = ([string]$Line.nom).Trim()

    # Supporte header "prenom" OU "prénom"
    $PrenomVal = $null
    if ($Line.PSObject.Properties.Name -contains "prenom") { $PrenomVal = $Line.prenom }
    elseif ($Line.PSObject.Properties.Name -contains "prénom") { $PrenomVal = $Line."prénom" }

    $Prenom = ([string]$PrenomVal).Trim()

    if ([string]::IsNullOrWhiteSpace($Nom) -or [string]::IsNullOrWhiteSpace($Prenom)) {
        continue
    }

    $SamAccountName = Get-UniqueSam -Prenom $Prenom -Nom $Nom
    $UPN = "$SamAccountName@laplateforme.io"
    $FullName = "$Prenom $Nom"

    # ===== C) Création utilisateur si absent =====
    try {
        if (-not (Get-ADUser -Filter "UserPrincipalName -eq '$UPN'" -ErrorAction SilentlyContinue)) {
            New-ADUser `
                -Name $FullName `
                -GivenName $Prenom `
                -Surname $Nom `
                -SamAccountName $SamAccountName `
                -UserPrincipalName $UPN `
                -AccountPassword $Password `
                -Enabled $true `
                -ChangePasswordAtLogon $true `
                -Path $UsersOU `
                -ErrorAction Stop | Out-Null

            Write-Host "[USER] $FullName créé (login: $SamAccountName)" -ForegroundColor Green
        } else {
            Write-Host "[USER] $FullName existe déjà (UPN: $UPN)" -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Host "[ERREUR USER] $FullName : $($_.Exception.Message)" -ForegroundColor Red
        continue
    }

    $GroupProps = $Line.PSObject.Properties | Where-Object {
        $_.Name -match '^groupe' -and -not [string]::IsNullOrWhiteSpace([string]$_.Value)
    }

    foreach ($G in $GroupProps) {
        $GroupName = ([string]$G.Value).Trim()
        if ([string]::IsNullOrWhiteSpace($GroupName)) { continue }

        # Créer groupe si absent
        try {
            if (-not (Get-ADGroup -Filter "Name -eq '$GroupName'" -ErrorAction SilentlyContinue)) {
                New-ADGroup -Name $GroupName -GroupScope Global -GroupCategory Security -Path $GroupsOU -ErrorAction Stop | Out-Null
                Write-Host "  + Groupe '$GroupName' créé." -ForegroundColor Yellow
            }
        } catch {
            Write-Host "  [ERREUR GROUPE] '$GroupName' : $($_.Exception.Message)" -ForegroundColor Red
            continue
        }

        # Ajouter l'utilisateur au groupe
        try {
            Add-ADGroupMember -Identity $GroupName -Members $SamAccountName -ErrorAction Stop
        } catch {
            # ignore si déjà membre
        }
    }
}

Write-Host "Terminé !" -ForegroundColor Cyan
