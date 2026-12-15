# TP de synthèse : infrastructure automatisée et portail web intégré

**PME SMARTTECH — domaine `glsi.lan`**
Services Réseaux Avancés — ESP UCAD — L3 GLSI — 2026-2027
Binôme : Moustapha Fall et Cheikh Mbacké Diène

Ce dépôt contient les fichiers de configuration, la matrice des droits, les scripts d'automatisation, les tests et le rapport du TP. Aucun mot de passe n'y est stocké.

Le rapport complet est dans [`rapport/rapport.md`](rapport/rapport.md), avec sa version PDF dans le même dossier.

## Schéma

![Schéma de l'architecture](rapport/images/00-schema-architecture.png)

## Plan d'adressage

| Machine | Nom DNS | Adresse | Obtention |
|---|---|---|---|
| PC-WIN (Windows 11) | pc-win.glsi.lan | 192.168.56.1 | carte hôte uniquement VirtualBox |
| srv (VM Ubuntu 26.04) | srv.glsi.lan | 192.168.56.10 | fixe (NetworkManager) |
| cli-linux (VM Ubuntu Server 26.04) | cli-linux.glsi.lan | 192.168.56.50 | DHCP Kea, réservation par MAC |
| clients dynamiques | — | 192.168.56.100 à .200 | plage Kea |
| alias | fichiers.glsi.lan, bureau.glsi.lan | CNAME vers srv | BIND9 |

Le réseau 192.168.56.0/24 n'a pas de passerelle. Seul srv a Internet, par sa carte en pont (enp0s3), dont l'adresse est variable et n'apparaît dans aucune configuration. Kea n'écoute que sur enp0s8.

Organisation : Cheikh travaillait sur son PC (VirtualBox, Windows). Moustapha administrait srv en SSH depuis sa machine Kali, par le réseau du partage de connexion (carte pont de srv). La Kali ne fait pas partie du réseau 192.168.56.0/24.

Démarrage de Kea : le fichier `configs/systemd/kea-dhcp4-server.service.d/attente-reseau.conf` fait attendre la carte enp0s8 à Kea. Installation sur srv : `sudo mkdir -p /etc/systemd/system/kea-dhcp4-server.service.d`, copie du fichier dans ce dossier, puis `sudo systemctl daemon-reload`. Si cli-linux n'a quand même pas d'adresse : `sudo ./scripts/deployer-configs.sh kea` sur srv, puis `sudo networkctl renew enp0s8` sur cli-linux.

## Matrice des droits

Source : [`spec/matrice-droits.yaml`](spec/matrice-droits.yaml).

| Utilisateur | Groupes | projets | direction (chiffré) | homes |
|---|---|---|---|---|
| bouki | glsi | écriture | aucun | le sien |
| toto | glsi | écriture | aucun | le sien |
| dg | glsi, direction | écriture | écriture | le sien |

## Utilisation

Sur **srv** :

```bash
sudo ./scripts/deployer-configs.sh kea      # ou dns | samba | ssh | novnc | tout
sudo ./scripts/appliquer-matrice.sh         # relançable sans erreur ni doublon
```

Sur **PC-WIN** (PowerShell administrateur, dossier `windows`) :

```powershell
powershell -ExecutionPolicy Bypass -File .\config-pcwin.ps1   # configuration
powershell -ExecutionPolicy Bypass -File .\reset-pcwin.ps1    # remise en état (fin de TP)
```

Sur **cli-linux** :

```bash
sudo ./tests/run-tests.sh                   # tous les tests, une seule commande
```

## Rapport de tests

Dernier passage : **49/49 tests réussis** (`tests/resultats/rapport-20261214-225102.txt`).

| Section | Tests |
|---|---|
| DHCP (adresse, serveur, DNS et domaine reçus) | 5 |
| DNS (A, CNAME, PTR, autorité, nom court, alias) | 11 |
| SSH par clé, mot de passe refusé | 2 |
| Ports (ouverts, fermés, RDP et noVNC via bureau.glsi.lan, 445 sur pc-win) | 10 |
| Matrice des droits (générée depuis le YAML) | 12 |
| Refus de l'accès invité | 3 |
| Chiffrement de direction (configuration + capture) | 3 |
| Montage permanent du partage Direction | 3 |

Après l'ajout d'un utilisateur (`awa`) dans la matrice, le script le crée et les tests passent à 53/53 sans autre modification.

## Arborescence

```
configs/kea/kea-dhcp4.conf              DHCP (enp0s8 uniquement)
configs/bind/                           named.conf.options, named.conf.local, zones directe et inverse
configs/samba/smb.conf                  Samba : projets, direction, homes
configs/ssh/sshd_config.d/10-glsi.conf  SSH par clé uniquement
configs/netplan/cli-linux.yaml          réseau de cli-linux
configs/systemd/novnc.service           noVNC sur 192.168.56.10:6080
configs/systemd/kea-dhcp4-server.service.d/attente-reseau.conf  Kea attend la carte enp0s8 au démarrage
configs/xrdp/xsession.exemple           session IceWM pour RDP
configs/vnc/xstartup                    session IceWM pour VNC :2
configs/cli-linux/                      ligne fstab et modèle d'identifiants cifs
spec/matrice-droits.yaml                qui accède à quoi
scripts/lire-matrice.py                 lecture et validation du YAML
scripts/appliquer-matrice.sh            groupes, utilisateurs, comptes Samba, dossiers
scripts/deployer-configs.sh             copie vers /etc, vérification, rechargement
windows/config-pcwin.ps1                configuration de PC-WIN
windows/reset-pcwin.ps1                 remise en état de PC-WIN
tests/run-tests.sh                      tests automatisés
tests/config.env                        paramètres des tests (sans secret)
tests/resultats/                        rapports de tests
rapport/                                rapport (Markdown + PDF) et figures
```

## Secrets (hors dépôt)

- Mots de passe Samba : `/root/tp-glsi-secrets/smb-utilisateurs.secrets` sur srv (600 root).
- Identifiants du partage Direction : `/etc/cifs-credentials/pcwin-direction` sur cli-linux (600 root).
- Mot de passe de `direction_smb` : demandé à l'écran par le script PowerShell.
- Les captures `.pcap` ne sont pas versionnées : elles contiennent l'échange d'authentification NTLM.
