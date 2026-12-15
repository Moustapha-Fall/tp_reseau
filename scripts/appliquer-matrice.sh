#!/usr/bin/env bash
# Applique spec/matrice-droits.yaml sur srv : groupes, groupes derives smb_*,
# utilisateurs, comptes Samba, dossiers. Idempotent (relancable sans doublon).
# Usage : sudo ./scripts/appliquer-matrice.sh [matrice.yaml]
set -euo pipefail
DEPOT="$(cd "$(dirname "$0")/.." && pwd)"
MATRICE="${1:-$DEPOT/spec/matrice-droits.yaml}"
LIRE="$DEPOT/scripts/lire-matrice.py"
SECRETS_DIR="/root/tp-glsi-secrets"
SECRETS="$SECRETS_DIR/smb-utilisateurs.secrets"
ok()   { printf '  [OK]    %s\n' "$*"; }
cree() { printf '  [CREE]  %s\n' "$*"; }
maj()  { printf '  [MAJ]   %s\n' "$*"; }
[[ $EUID -eq 0 ]] || { echo "A lancer avec sudo." >&2; exit 1; }
[[ -f $MATRICE ]] || { echo "Matrice introuvable : $MATRICE" >&2; exit 1; }
for cmd in python3 pdbedit smbpasswd testparm openssl; do
  command -v "$cmd" >/dev/null || { echo "Commande manquante : $cmd" >&2; exit 1; }
done
# 1) Valider la matrice AVANT de toucher au systeme
python3 "$LIRE" "$MATRICE" utilisateurs >/dev/null
# 2) Fichier des secrets (cree une seule fois, 600)
install -d -m 700 -o root -g root "$SECRETS_DIR"
[[ -f $SECRETS ]] || install -m 600 -o root -g root /dev/null "$SECRETS"
chmod 600 "$SECRETS"
mot_de_passe() {
  local u=$1 p
  p=$(awk -F: -v u="$u" '$1==u {print substr($0, length(u)+2); exit}' "$SECRETS")
  if [[ -z $p ]]; then
    p=$(openssl rand -base64 18 | tr -dc 'A-Za-z0-9' | cut -c1-16)
    printf '%s:%s\n' "$u" "$p" >> "$SECRETS"
  fi
  printf '%s' "$p"
}
echo "== Groupes metier"
while read -r g; do
  if getent group "$g" >/dev/null; then ok "groupe $g"; else groupadd "$g"; cree "groupe $g"; fi
done < <(python3 "$LIRE" "$MATRICE" groupes)
echo "== Partages : groupes derives et dossiers"
while IFS=$'\t' read -r part chemin chiff; do
  for g in "smb_${part}_acces" "smb_${part}_ecriture"; do
    if getent group "$g" >/dev/null; then ok "groupe $g"; else groupadd "$g"; cree "groupe $g"; fi
  done
  if [[ -d $chemin ]]; then ok "dossier $chemin"; else mkdir -p "$chemin"; cree "dossier $chemin"; fi
  chown root:"smb_${part}_acces" "$chemin"
  chmod 2770 "$chemin"
  ok "droits $chemin -> root:smb_${part}_acces 2770 (chiffrement: $chiff)"
done < <(python3 "$LIRE" "$MATRICE" partages)
echo "== Utilisateurs et comptes Samba"
while IFS=$'\t' read -r u groupes; do
  if id "$u" >/dev/null 2>&1; then ok "utilisateur $u"
  else useradd -m -s /usr/sbin/nologin -c "SMARTTECH $u" "$u"; cree "utilisateur $u"; fi
  actuels=$(id -nG "$u" | tr ' ' '\n' | { grep -vx "$u" || true; } | sort | paste -sd, -)
  voulus=$(tr ',' '\n' <<<"$groupes" | sed '/^$/d' | sort | paste -sd, -)
  if [[ $actuels == "$voulus" ]]; then ok "groupes de $u : ${voulus:-aucun}"
  else usermod -G "$voulus" "$u"; maj "groupes de $u : ${actuels:-aucun} -> ${voulus:-aucun}"; fi
  chmod 700 "/home/$u"
  if pdbedit -L -u "$u" >/dev/null 2>&1; then
    smbpasswd -e "$u" >/dev/null; ok "compte Samba $u (actif)"
  else
    p=$(mot_de_passe "$u")
    printf '%s\n%s\n' "$p" "$p" | smbpasswd -s -a "$u" >/dev/null
    cree "compte Samba $u (mot de passe dans $SECRETS)"
  fi
done < <(python3 "$LIRE" "$MATRICE" utilisateurs)
# Copie des secrets pour l'administrateur (recuperee par cli-linux pour les tests)
if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then
  home_admin=$(getent passwd "$SUDO_USER" | cut -d: -f6)
  install -d -m 700 -o "$SUDO_USER" -g "$SUDO_USER" "$home_admin/.tp-glsi"
  install -m 600 -o "$SUDO_USER" -g "$SUDO_USER" "$SECRETS" "$home_admin/.tp-glsi/smb-utilisateurs.secrets"
  ok "copie des secrets dans $home_admin/.tp-glsi/ (chmod 600)"
fi
echo "== Verification et rechargement de Samba"
testparm -s >/dev/null 2>&1 || { echo "testparm signale une erreur dans smb.conf" >&2; exit 1; }
ok "testparm sans erreur"
if systemctl is-active --quiet smbd; then smbcontrol smbd reload-config && ok "smbd recharge"
else echo "  [ATTENTION] smbd n'est pas actif"; fi
echo "Termine."
