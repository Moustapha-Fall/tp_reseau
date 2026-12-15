#!/usr/bin/env bash
# Copie les configs versionnees vers /etc, les VERIFIE, recharge le service.
# Usage : sudo ./scripts/deployer-configs.sh kea|dns|samba|ssh|novnc|tout
set -euo pipefail
DEPOT="$(cd "$(dirname "$0")/.." && pwd)"
C="$DEPOT/configs"
SAUV="/root/tp-glsi-sauvegardes/$(date +%Y%m%d-%H%M%S)"
[[ $EUID -eq 0 ]] || { echo "A lancer avec sudo." >&2; exit 1; }
mkdir -p "$SAUV"
copier() {
  local src=$1 dst=$2 mode=$3 own=$4
  if [[ -e $dst ]]; then mkdir -p "$SAUV$(dirname "$dst")"; cp -a "$dst" "$SAUV$dst"; fi
  install -D -m "$mode" -o "${own%:*}" -g "${own#*:}" "$src" "$dst"
  echo "  copie : $dst"
}
restaurer() {
  local dst=$1
  if [[ -e $SAUV$dst ]]; then cp -a "$SAUV$dst" "$dst"; else rm -f "$dst"; fi
  echo "  RESTAURE : $dst"
}
deployer_kea() {
  echo "== Kea"
  copier "$C/kea/kea-dhcp4.conf" /etc/kea/kea-dhcp4.conf 640 root:_kea
  if runuser -u _kea -- kea-dhcp4 -t /etc/kea/kea-dhcp4.conf >/tmp/kea-check.log 2>&1; then
    echo "  kea-dhcp4 -t : OK"; systemctl restart kea-dhcp4-server; systemctl is-active kea-dhcp4-server
  else tail -5 /tmp/kea-check.log; restaurer /etc/kea/kea-dhcp4.conf; return 1; fi
}
deployer_dns() {
  echo "== BIND"
  copier "$C/bind/named.conf.options" /etc/bind/named.conf.options 644 root:bind
  copier "$C/bind/named.conf.local"   /etc/bind/named.conf.local   644 root:bind
  copier "$C/bind/zones/db.glsi.lan"   /etc/bind/zones/db.glsi.lan   644 root:bind
  copier "$C/bind/zones/db.192.168.56" /etc/bind/zones/db.192.168.56 644 root:bind
  if named-checkconf && named-checkzone glsi.lan /etc/bind/zones/db.glsi.lan \
     && named-checkzone 56.168.192.in-addr.arpa /etc/bind/zones/db.192.168.56; then
    systemctl reload named || systemctl restart named; systemctl is-active named
  else for f in named.conf.options named.conf.local zones/db.glsi.lan zones/db.192.168.56; do restaurer "/etc/bind/$f"; done; return 1; fi
}
deployer_samba() {
  echo "== Samba"
  copier "$C/samba/smb.conf" /etc/samba/smb.conf 644 root:root
  if testparm -s >/dev/null 2>&1; then echo "  testparm : OK"; systemctl restart smbd; systemctl is-active smbd
  else testparm -s 2>&1 | tail -5; restaurer /etc/samba/smb.conf; return 1; fi
}
deployer_ssh() {
  echo "== SSH (garder une session SSH ouverte)"
  copier "$C/ssh/sshd_config.d/10-glsi.conf" /etc/ssh/sshd_config.d/10-glsi.conf 644 root:root
  if sshd -t; then echo "  sshd -t : OK"; systemctl reload ssh 2>/dev/null || systemctl restart ssh
    sshd -T 2>/dev/null | grep -Ei '^(passwordauthentication|authenticationmethods|permitrootlogin)'
  else restaurer /etc/ssh/sshd_config.d/10-glsi.conf; return 1; fi
}
deployer_novnc() {
  echo "== noVNC"
  copier "$C/systemd/novnc.service" /etc/systemd/system/novnc.service 644 root:root
  systemctl daemon-reload; systemctl enable --now novnc; systemctl restart novnc; systemctl is-active novnc
}
case "${1:-}" in
  kea) deployer_kea ;; dns) deployer_dns ;; samba) deployer_samba ;;
  ssh) deployer_ssh ;; novnc) deployer_novnc ;;
  tout) deployer_kea; deployer_dns; deployer_samba; deployer_novnc; deployer_ssh ;;
  *) echo "Usage : sudo $0 kea|dns|samba|ssh|novnc|tout" >&2; exit 1 ;;
esac
echo "Sauvegardes dans $SAUV"
