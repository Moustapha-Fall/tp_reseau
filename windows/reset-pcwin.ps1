#Requires -RunAsAdministrator
<#
  reset-pcwin.ps1 - Remise en etat de PC-WIN apres le TP SMARTTECH

  Lancement (PowerShell en administrateur) :
      powershell -ExecutionPolicy Bypass -File .\reset-pcwin.ps1
      (ajouter -GarderDonnees pour ne pas supprimer C:\Partages\Direction)

  Defait tout ce que config-pcwin.ps1 a cree, en s'appuyant sur
  C:\ProgramData\TP-GLSI\etat-initial.json. Relancable sans erreur.
  SMBv1 n'est JAMAIS reactive s'il etait deja desactive avant le TP.
#>

param(
    [string]$Groupe      = "GRP_Direction",
    [string]$Utilisateur = "direction_smb",
    [string]$Dossier     = "C:\Partages\Direction",
    [string]$Partage     = "Direction",
    [switch]$GarderDonnees
)

$ErrorActionPreference = "Stop"
$EtatDir  = "C:\ProgramData\TP-GLSI"
$EtatFile = Join-Path $EtatDir "etat-initial.json"
$Marque   = "TP-GLSI"

function Ok($m)   { Write-Host "  [OK]      $m" -ForegroundColor Green }
function Suppr($m){ Write-Host "  [RETIRE]  $m" -ForegroundColor Cyan }

$etat = $null
if (Test-Path $EtatFile) { $etat = Get-Content $EtatFile -Raw | ConvertFrom-Json }
else { Write-Host "  [ATTENTION] etat initial introuvable : on retire tout ce qui porte la marque $Marque" -ForegroundColor Yellow }

Write-Host "== Connexions SMB ouvertes depuis ce PC vers glsi.lan"
# cmd /c : les erreurs "aucune connexion" restent dans cmd et ne stoppent pas le script
cmd /c "net use * /delete /y >nul 2>&1"
foreach ($cible in @("srv.glsi.lan", "fichiers.glsi.lan", "192.168.56.10")) {
    cmd /c "cmdkey /delete:$cible >nul 2>&1"
}
Ok "lecteurs reseau et identifiants memorises retires"

Write-Host "== Partage"
if (Get-SmbShare -Name $Partage -ErrorAction SilentlyContinue) {
    Remove-SmbShare -Name $Partage -Force; Suppr "partage $Partage"
} else { Ok "partage $Partage absent" }

Write-Host "== Dossier"
if ((Test-Path $Dossier) -and -not $GarderDonnees -and -not ($etat -and $etat.DossierExistait)) {
    Remove-Item -Path $Dossier -Recurse -Force; Suppr "dossier $Dossier"
    $parent = Split-Path $Dossier -Parent
    if ((Test-Path $parent) -and -not (Get-ChildItem $parent -Force)) { Remove-Item $parent -Force; Suppr "dossier $parent (vide)" }
} else { Ok "dossier conserve ou absent" }

Write-Host "== Utilisateur et groupe"
if ((Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue) -and -not ($etat -and $etat.UtilisateurExistait)) {
    Remove-LocalUser -Name $Utilisateur; Suppr "utilisateur $Utilisateur"
} else { Ok "utilisateur $Utilisateur absent ou existait avant le TP" }
if ((Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue) -and -not ($etat -and $etat.GroupeExistait)) {
    Remove-LocalGroup -Name $Groupe; Suppr "groupe $Groupe"
} else { Ok "groupe $Groupe absent ou existait avant le TP" }

Write-Host "== Pare-feu"
$regles = Get-NetFirewallRule -Group $Marque -ErrorAction SilentlyContinue
if ($regles) { $regles | Remove-NetFirewallRule; Suppr "regles du groupe $Marque" } else { Ok "aucune regle $Marque" }

Write-Host "== NRPT"
$nrpt = Get-DnsClientNrptRule | Where-Object { $_.Comment -eq $Marque }
if ($nrpt) { $nrpt | ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force }; Suppr "regles NRPT $Marque" }
else { Ok "aucune regle NRPT $Marque" }
Clear-DnsClientCache

Write-Host "== SMBv1"
if ($etat -and $etat.EnableSMB1Protocol -eq $true) {
    Write-Host "  [INFO] SMBv1 etait actif avant le TP. Il reste DESACTIVE volontairement (protocole vulnerable)." -ForegroundColor Yellow
} else { Ok "SMBv1 reste desactive (etat d'origine)" }

if (Test-Path $EtatDir) { Remove-Item $EtatDir -Recurse -Force; Suppr "$EtatDir" }

Write-Host "== Verification"
Write-Host ("  Partage Direction : " + [bool](Get-SmbShare -Name $Partage -ErrorAction SilentlyContinue))
Write-Host ("  Utilisateur      : " + [bool](Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue))
Write-Host ("  Regles pare-feu  : " + [bool](Get-NetFirewallRule -Group $Marque -ErrorAction SilentlyContinue))
Write-Host ("  Regles NRPT      : " + [bool](Get-DnsClientNrptRule | Where-Object { $_.Comment -eq $Marque }))
Write-Host "PC-WIN remis en etat (tout doit afficher False)."
