#Requires -RunAsAdministrator
<#
  config-pcwin.ps1 - Configuration de PC-WIN pour le TP SMARTTECH (glsi.lan)

  Lancement (PowerShell en administrateur, dans le dossier windows du depot) :
      powershell -ExecutionPolicy Bypass -File .\config-pcwin.ps1

  Ce que fait le script (relancable sans erreur ni doublon) :
    1. sauvegarde l'etat initial (une seule fois) pour reset-pcwin.ps1
    2. desactive SMBv1 cote serveur
    3. cree le groupe local et l'utilisateur local du partage Direction
    4. cree le dossier, pose les droits NTFS, cree le partage SMB Direction
    5. ouvre le port 445 et le ping pour le reseau hote uniquement (tous profils)
    6. ajoute les regles NRPT : glsi.lan et la zone inverse vers 192.168.56.10
  Aucun mot de passe dans ce fichier : il est demande a l'execution.
#>

param(
    [string]$SrvDns      = "192.168.56.10",
    [string]$Reseau      = "192.168.56.0/24",
    [string]$Groupe      = "GRP_Direction",
    [string]$Utilisateur = "direction_smb",
    [string]$Dossier     = "C:\Partages\Direction",
    [string]$Partage     = "Direction"
)

$ErrorActionPreference = "Stop"
$EtatDir  = "C:\ProgramData\TP-GLSI"
$EtatFile = Join-Path $EtatDir "etat-initial.json"
$Marque   = "TP-GLSI"   # groupe des regles pare-feu et commentaire NRPT

function Ok($m)   { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Cree($m) { Write-Host "  [CREE] $m" -ForegroundColor Cyan }

# Nom du groupe Administrateurs quelle que soit la langue de Windows (SID fixe)
$Admins = (New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")).Translate(
            [System.Security.Principal.NTAccount]).Value

Write-Host "== 1. Etat initial"
if (-not (Test-Path $EtatFile)) {
    New-Item -ItemType Directory -Force -Path $EtatDir | Out-Null
    $etat = [ordered]@{
        date                = (Get-Date).ToString("s")
        EnableSMB1Protocol  = (Get-SmbServerConfiguration).EnableSMB1Protocol
        GroupeExistait      = [bool](Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue)
        UtilisateurExistait = [bool](Get-LocalUser  -Name $Utilisateur -ErrorAction SilentlyContinue)
        DossierExistait     = (Test-Path $Dossier)
    }
    $etat | ConvertTo-Json | Set-Content -Path $EtatFile -Encoding UTF8
    Cree "etat initial sauvegarde dans $EtatFile"
} else { Ok "etat initial deja sauvegarde ($EtatFile)" }

Write-Host "== 2. SMBv1"
if ((Get-SmbServerConfiguration).EnableSMB1Protocol) {
    Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force
    Cree "SMBv1 desactive cote serveur"
} else { Ok "SMBv1 deja desactive cote serveur" }
$f = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol
Ok "fonctionnalite Windows SMB1Protocol : $($f.State)"

Write-Host "== 3. Groupe et utilisateur locaux"
if (-not (Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue)) {
    New-LocalGroup -Name $Groupe -Description "SMARTTECH - acces au partage Direction" | Out-Null
    Cree "groupe $Groupe"
} else { Ok "groupe $Groupe" }

if (-not (Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue)) {
    $mdp = Read-Host "Mot de passe pour $Utilisateur (ne sera pas affiche)" -AsSecureString
    New-LocalUser -Name $Utilisateur -Password $mdp -PasswordNeverExpires `
        -UserMayNotChangePassword -Description "SMARTTECH - compte du partage Direction" | Out-Null
    Cree "utilisateur $Utilisateur"
} else { Ok "utilisateur $Utilisateur" }

$membres = Get-LocalGroupMember -Group $Groupe -ErrorAction SilentlyContinue |
           ForEach-Object { $_.Name.Split('\')[-1] }
if ($membres -notcontains $Utilisateur) {
    Add-LocalGroupMember -Group $Groupe -Member $Utilisateur
    Cree "$Utilisateur ajoute a $Groupe"
} else { Ok "$Utilisateur deja membre de $Groupe" }

Write-Host "== 4. Dossier, droits NTFS et partage"
if (-not (Test-Path $Dossier)) {
    New-Item -ItemType Directory -Path $Dossier | Out-Null
    Cree "dossier $Dossier"
} else { Ok "dossier $Dossier" }

# NTFS : on coupe l'heritage (/inheritance:r) et on ne garde que :
#   Administrateurs (S-1-5-32-544) et SYSTEM (S-1-5-18) : controle total
#   GRP_Direction : modification (lire, ecrire, supprimer, pas changer les droits)
# (OI)(CI) = herite par les fichiers et sous-dossiers
& icacls $Dossier /inheritance:r `
    /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${Groupe}:(OI)(CI)M" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls a echoue" }
Ok "droits NTFS poses (Administrateurs F, SYSTEM F, $Groupe M)"

# Droits de PARTAGE : Administrateurs controle total, GRP_Direction modifier.
# Pas de "Tout le monde". Le droit effectif = le plus restrictif des deux (partage et NTFS).
if (-not (Get-SmbShare -Name $Partage -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $Partage -Path $Dossier -FullAccess $Admins `
        -ChangeAccess "$env:COMPUTERNAME\$Groupe" -FolderEnumerationMode AccessBased `
        -Description "SMARTTECH Direction" | Out-Null
    Cree "partage \\$env:COMPUTERNAME\$Partage"
} else {
    Grant-SmbShareAccess -Name $Partage -AccountName $Admins -AccessRight Full -Force | Out-Null
    Grant-SmbShareAccess -Name $Partage -AccountName "$env:COMPUTERNAME\$Groupe" -AccessRight Change -Force | Out-Null
    Ok "partage $Partage (droits remis)"
}
# Retirer "Tout le monde" s'il a ete ajoute a la main (SID S-1-1-0)
$Everyone = (New-Object System.Security.Principal.SecurityIdentifier("S-1-1-0")).Translate(
              [System.Security.Principal.NTAccount]).Value
if (Get-SmbShareAccess -Name $Partage | Where-Object { $_.AccountName -eq $Everyone }) {
    Revoke-SmbShareAccess -Name $Partage -AccountName $Everyone -Force | Out-Null
    Cree "acces '$Everyone' retire du partage"
}

Write-Host "== 5. Pare-feu (la carte hote uniquement est souvent en profil Public)"
if (-not (Get-NetFirewallRule -DisplayName "$Marque SMB 445" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "$Marque SMB 445" -Group $Marque -Direction Inbound `
        -Protocol TCP -LocalPort 445 -RemoteAddress $Reseau -Profile Any -Action Allow | Out-Null
    Cree "regle entrante TCP 445 depuis $Reseau (tous profils)"
} else { Ok "regle $Marque SMB 445" }
if (-not (Get-NetFirewallRule -DisplayName "$Marque ICMP" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "$Marque ICMP" -Group $Marque -Direction Inbound `
        -Protocol ICMPv4 -IcmpType 8 -RemoteAddress $Reseau -Profile Any -Action Allow | Out-Null
    Cree "regle entrante ping depuis $Reseau (tous profils)"
} else { Ok "regle $Marque ICMP" }

Write-Host "== 6. Regles NRPT (resolution ciblee de glsi.lan)"
foreach ($ns in @(".glsi.lan", ".56.168.192.in-addr.arpa")) {
    $r = Get-DnsClientNrptRule | Where-Object { $_.Namespace -contains $ns }
    if (-not $r) {
        Add-DnsClientNrptRule -Namespace $ns -NameServers $SrvDns -Comment $Marque | Out-Null
        Cree "NRPT $ns -> $SrvDns"
    } else { Ok "NRPT $ns" }
}
Clear-DnsClientCache

Write-Host "== Resume"
Get-SmbServerConfiguration | Select-Object EnableSMB1Protocol, EnableSMB2Protocol | Format-Table -AutoSize
Get-SmbShareAccess -Name $Partage | Format-Table Name, AccountName, AccessControlType, AccessRight -AutoSize
& icacls $Dossier
Get-DnsClientNrptRule | Where-Object { $_.Comment -eq $Marque } | Format-Table Namespace, NameServers -AutoSize
try {
    Resolve-DnsName srv.glsi.lan -ErrorAction Stop | Format-Table Name, Type, IPAddress -AutoSize
} catch { Write-Host "  [ATTENTION] srv.glsi.lan ne se resout pas encore (srv/BIND demarre ?)" -ForegroundColor Yellow }
Write-Host "Termine."
