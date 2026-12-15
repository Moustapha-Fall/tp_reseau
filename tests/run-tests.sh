#!/usr/bin/env bash
# Tests automatises du TP - a lancer sur cli-linux : sudo ./tests/run-tests.sh
# sudo : necessaire pour tcpdump et le bail DHCP. SSH/scp avec le compte normal.
# Code de sortie = nombre d'echecs (0 = tout est bon).
set -uo pipefail
DEPOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$DEPOT/tests/config.env"
MATRICE="$DEPOT/spec/matrice-droits.yaml"
LIRE="$DEPOT/scripts/lire-matrice.py"
[[ $EUID -eq 0 && -n ${SUDO_USER:-} ]] || { echo "Lancer avec : sudo $0" >&2; exit 2; }
USR="$SUDO_USER"
HOME_USR=$(getent passwd "$USR" | cut -d: -f6)
SECRETS="$HOME_USR/.tp-glsi/smb-utilisateurs.secrets"
en_user() { sudo -u "$USR" -H "$@"; }
TMP=$(mktemp -d); chmod 700 "$TMP"; chown "$USR" "$TMP"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$DEPOT/tests/resultats"
RAPPORT="$DEPOT/tests/resultats/rapport-$(date +%Y%m%d-%H%M%S).txt"
exec > >(tee "$RAPPORT") 2>&1
REUSSIS=0; ECHECS=0
ok()  { REUSSIS=$((REUSSIS+1)); printf '  [PASS] %s\n' "$*"; }
ko()  { ECHECS=$((ECHECS+1));   printf '  [FAIL] %s\n' "$*"; }
verif() { local desc=$1; shift; if "$@" >/dev/null 2>&1; then ok "$desc"; else ko "$desc"; fi; }
titre() { printf '\n== %s\n' "$*"; }
echo "Tests TP synthese SMARTTECH - $(date '+%d/%m/%Y %H:%M:%S') - machine $(hostname)"

if [[ ${1:-} != "--sans-synchro" ]]; then
  titre "Recuperation de la matrice et des secrets depuis srv"
  if en_user scp -q -o BatchMode=yes "$SRV_ADMIN@$SRV_NOM:$DEPOT_SRV/spec/matrice-droits.yaml" "$TMP/m.yaml" \
     && en_user mkdir -p -m 700 "$(dirname "$SECRETS")" \
     && en_user scp -q -o BatchMode=yes "$SRV_ADMIN@$SRV_NOM:.tp-glsi/smb-utilisateurs.secrets" "$SECRETS"; then
    cp "$TMP/m.yaml" "$MATRICE"; chmod 600 "$SECRETS"; echo "  matrice et secrets a jour"
  else echo "  ATTENTION : synchro impossible, on garde les fichiers locaux"; fi
fi
[[ -r $SECRETS ]] || { echo "Fichier secrets absent : $SECRETS" >&2; exit 2; }

titre "1. Adresse et DNS recus par DHCP"
IFACE=$(ip -4 -o addr show | awk '$4 ~ /^192\.168\.56\./ {print $2; exit}')
if [[ -z $IFACE ]]; then ko "aucune carte sur 192.168.56.0/24"
else
  echo "  carte : $IFACE"
  verif "adresse $CLI_IP/24 sur $IFACE" bash -c "ip -4 -o addr show dev $IFACE | grep -q ' $CLI_IP/24 '"
  verif "adresse obtenue dynamiquement (bail DHCP)" bash -c "ip -4 -o addr show dev $IFACE | grep -q dynamic"
  bail="/run/systemd/netif/leases/$(cat /sys/class/net/"$IFACE"/ifindex)"
  if [[ -f $bail ]]; then verif "bail fourni par le serveur $SRV_IP" grep -q "^SERVER_ADDRESS=$SRV_IP$" "$bail"
  else verif "bail fourni par le serveur $SRV_IP" bash -c "nmcli -t -f DHCP4 device show $IFACE | grep -q 'dhcp_server_identifier = $SRV_IP$'"; fi
  verif "DNS recu : $SRV_IP" bash -c "resolvectl dns $IFACE | grep -qw '$SRV_IP'"
  verif "domaine recu : $DOMAINE" bash -c "resolvectl domain $IFACE | grep -qw '$DOMAINE'"
fi

titre "2. Resolutions DNS (serveur $SRV_IP)"
verif "A    $SRV_NOM -> $SRV_IP"        bash -c "[[ \$(dig +short @$SRV_IP $SRV_NOM A) == $SRV_IP ]]"
verif "A    $PCWIN_NOM -> $PCWIN_IP"    bash -c "[[ \$(dig +short @$SRV_IP $PCWIN_NOM A) == $PCWIN_IP ]]"
verif "A    $CLI_NOM -> $CLI_IP"        bash -c "[[ \$(dig +short @$SRV_IP $CLI_NOM A) == $CLI_IP ]]"
verif "CNAME $ALIAS_FICHIERS -> $SRV_NOM." bash -c "[[ \$(dig +short @$SRV_IP $ALIAS_FICHIERS CNAME) == $SRV_NOM. ]]"
verif "CNAME $ALIAS_BUREAU -> $SRV_NOM."   bash -c "[[ \$(dig +short @$SRV_IP $ALIAS_BUREAU CNAME) == $SRV_NOM. ]]"
verif "PTR  $SRV_IP -> $SRV_NOM."       bash -c "[[ \$(dig +short @$SRV_IP -x $SRV_IP) == $SRV_NOM. ]]"
verif "PTR  $PCWIN_IP -> $PCWIN_NOM."   bash -c "[[ \$(dig +short @$SRV_IP -x $PCWIN_IP) == $PCWIN_NOM. ]]"
verif "PTR  $CLI_IP -> $CLI_NOM."       bash -c "[[ \$(dig +short @$SRV_IP -x $CLI_IP) == $CLI_NOM. ]]"
verif "reponse faisant autorite (drapeau aa)" bash -c "dig @$SRV_IP $SRV_NOM | grep -q 'flags:.* aa'"
verif "nom court 'srv' resolu par le systeme" bash -c "getent hosts srv | grep -q '^$SRV_IP '"
verif "$ALIAS_BUREAU resolu par le systeme -> $SRV_IP" bash -c "getent ahostsv4 $ALIAS_BUREAU | grep -q '^$SRV_IP '"

titre "3. SSH par cle uniquement"
verif "connexion par cle a $SRV_ADMIN@$SRV_NOM" en_user ssh -o BatchMode=yes -o ConnectTimeout=5 "$SRV_ADMIN@$SRV_NOM" true
sortie=$(en_user ssh -o BatchMode=yes -o ConnectTimeout=5 -o PubkeyAuthentication=no \
         -o PreferredAuthentications=password,keyboard-interactive "$SRV_ADMIN@$SRV_NOM" true 2>&1)
if grep -q 'Permission denied (publickey)' <<<"$sortie"; then ok "mot de passe refuse (publickey seulement)"
else ko "mot de passe refuse - sortie : $sortie"; fi

titre "4. Ports"
for p in $PORTS_OUVERTS_SRV; do verif "port $p ouvert sur $SRV_NOM" nc -z -w 3 "$SRV_NOM" "$p"; done
for p in $PORTS_FERMES_SRV; do
  if nc -z -w 3 "$SRV_NOM" "$p" >/dev/null 2>&1; then ko "port $p ferme sur $SRV_NOM"; else ok "port $p ferme sur $SRV_NOM"; fi
done
verif "RDP joignable par $ALIAS_BUREAU:3389" nc -z -w 3 "$ALIAS_BUREAU" 3389
verif "noVNC repond sur http://$ALIAS_BUREAU:6080/vnc.html" bash -c "curl -fsS -o /dev/null -m 5 http://$ALIAS_BUREAU:6080/vnc.html"
verif "port 445 ouvert sur $PCWIN_NOM" nc -z -w 3 "$PCWIN_NOM" 445

titre "5. Matrice des droits (tests generes depuis $MATRICE)"
mdp() { awk -F: -v u="$1" '$1==u {print substr($0, length(u)+2); exit}' "$SECRETS"; }
auth() { local f="$TMP/auth_$1"
  ( umask 077; printf 'username = %s\npassword = %s\ndomain = %s\n' "$1" "$(mdp "$1")" "$SAMBA_WORKGROUP" > "$f" ); echo "$f"; }
smb() { local u=$1 part=$2; shift 2
  smbclient "//$SRV_NOM/$part" -A "$(auth "$u")" --option='client min protocol=SMB3' "$@" 2>&1; }
echo "test matrice $(date)" > "$TMP/fichier_test.txt"
python3 "$LIRE" "$MATRICE" attendus > "$TMP/attendus.tsv" || ko "matrice illisible"
while IFS=$'\t' read -r u part droit; do
  [[ -n $(mdp "$u") ]] || { ko "$u : pas de mot de passe dans $SECRETS"; continue; }
  lect=$(smb "$u" "$part" -c 'ls')
  nom="test_${u}_$$.txt"
  ecr=$(smb "$u" "$part" -c "put $TMP/fichier_test.txt $nom; ls $nom; rm $nom")
  lect_ok=0; ecr_ok=0
  ! grep -q 'NT_STATUS' <<<"$lect" && lect_ok=1
  ! grep -q 'NT_STATUS' <<<"$ecr" && grep -q "$nom" <<<"$ecr" && ecr_ok=1
  case $droit in
    ecriture) [[ $lect_ok == 1 && $ecr_ok == 1 ]] && ok "$u sur $part : ecriture" \
                || ko "$u sur $part : ecriture attendue ($(grep -o 'NT_STATUS_[A-Z_]*' <<<"$lect$ecr" | head -1))" ;;
    lecture)  [[ $lect_ok == 1 && $ecr_ok == 0 ]] && ok "$u sur $part : lecture seule" || ko "$u sur $part : lecture seule attendue" ;;
    aucun)    [[ $lect_ok == 0 ]] && ok "$u sur $part : refuse ($(grep -o 'NT_STATUS_[A-Z_]*' <<<"$lect" | head -1))" \
                || ko "$u sur $part : refus attendu, acces obtenu" ;;
  esac
done < "$TMP/attendus.tsv"

titre "6. Refus de l'acces invite / anonyme"
part1=$(python3 "$LIRE" "$MATRICE" partages | head -1 | cut -f1)
s=$(smbclient -N "//$SRV_NOM/$part1" -c ls 2>&1)
grep -q 'NT_STATUS' <<<"$s" && ok "anonyme refuse sur $part1 ($(grep -o 'NT_STATUS_[A-Z_]*' <<<"$s" | head -1))" || ko "anonyme refuse sur $part1"
s=$(smbclient -N -L "//$SRV_NOM" 2>&1)
grep -q 'NT_STATUS' <<<"$s" && ok "liste anonyme des partages refusee" || ko "liste anonyme des partages refusee"
s=$(smbclient "//$SRV_NOM/$part1" -U 'guest%' -c ls 2>&1)
grep -q 'NT_STATUS' <<<"$s" && ok "compte guest refuse" || ko "compte guest refuse"

titre "7. Chiffrement du partage direction"
p_chiff=$(python3 "$LIRE" "$MATRICE" partages | awk -F'\t' '$3=="oui"{print $1; exit}')
p_clair=$(python3 "$LIRE" "$MATRICE" partages | awk -F'\t' '$3=="non"{print $1; exit}')
u_chiff=$(awk -F'\t' -v p="$p_chiff" '$2==p && $3=="ecriture"{print $1; exit}' "$TMP/attendus.tsv")
u_clair=$(awk -F'\t' -v p="$p_clair" '$2==p && $3=="ecriture"{print $1; exit}' "$TMP/attendus.tsv")
val=$(en_user ssh -o BatchMode=yes -o ConnectTimeout=5 "$SRV_ADMIN@$SRV_NOM" \
      "testparm -s --section-name $p_chiff --parameter-name 'server smb encrypt'" 2>/dev/null)
[[ $val == "required" ]] && ok "smb.conf de srv : server smb encrypt = required sur $p_chiff" \
  || ko "smb.conf de srv : server smb encrypt = required sur $p_chiff (lu : ${val:-rien})"
capture() { local u=$1 part=$2 pcap=$3 marque="MARQUEUR_GLSI_$RANDOM$RANDOM"
  echo "$marque" > "$TMP/marque.txt"
  tcpdump -i "$IFACE" -s 0 -U -w "$pcap" "host $SRV_IP and tcp port 445" >/dev/null 2>&1 &
  local pid=$!; sleep 2
  smb "$u" "$part" -c "put $TMP/marque.txt marque_$$.txt; rm marque_$$.txt" >/dev/null
  sleep 2; kill "$pid"; wait "$pid" 2>/dev/null
  tcpdump -r "$pcap" -A 2>/dev/null | grep -c "$marque"; }
n_clair=$(capture "$u_clair" "$p_clair" "$TMP/clair.pcap")
n_chiff=$(capture "$u_chiff" "$p_chiff" "$TMP/chiffre.pcap")
[[ $n_clair -gt 0 ]] && ok "temoin : contenu lisible dans la capture sur $p_clair ($n_clair paquet(s))" || ko "temoin : contenu lisible sur $p_clair"
[[ $n_chiff -eq 0 ]] && ok "contenu illisible dans la capture sur $p_chiff (chiffre)" || ko "contenu illisible sur $p_chiff"
cp "$TMP/clair.pcap" "$TMP/chiffre.pcap" "$DEPOT/tests/resultats/" 2>/dev/null

titre "8. Montage permanent du partage Direction de PC-WIN"
ls "$MONTAGE_DIRECTION" >/dev/null 2>&1
verif "//$PCWIN_NOM/Direction monte sur $MONTAGE_DIRECTION" \
      bash -c "findmnt -t cifs -n -o SOURCE '$MONTAGE_DIRECTION' | grep -qi '//$PCWIN_NOM/Direction'"
verif "ecriture possible dans $MONTAGE_DIRECTION" bash -c "touch '$MONTAGE_DIRECTION/.test_$$' && rm '$MONTAGE_DIRECTION/.test_$$'"
cred=$(awk -v m="$MONTAGE_DIRECTION" '$2==m { n=split($4,o,","); for(i=1;i<=n;i++) if (o[i] ~ /^credentials=/) { sub(/^credentials=/,"",o[i]); print o[i] } }' /etc/fstab)
if [[ -n $cred && $(stat -c '%a %U' "$cred" 2>/dev/null) == "600 root" ]]; then ok "identifiants proteges : $cred (600, root)"
else ko "identifiants proteges (credentials= dans /etc/fstab, fichier en 600 root)"; fi

TOTAL=$((REUSSIS+ECHECS))
printf '\n== BILAN : %d/%d tests reussis, %d echec(s)\n' "$REUSSIS" "$TOTAL" "$ECHECS"
echo "Rapport enregistre : $RAPPORT"
exit "$ECHECS"
