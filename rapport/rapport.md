<div class="garde" align="center">

<img src="images/logo-ucad.png" width="190" alt="Logo UCAD">

<h1 class="titre-garde">Services Réseaux Avancés</h1>

<p class="sous-titre">Rapport de TP de synthèse — Infrastructure automatisée et portail web intégré<br>PME SMARTTECH — domaine glsi.lan</p>

<p class="infos">Établissement : ESP UCAD<br>
Étudiants : Moustapha Fall et Cheikh Mbacké Diène<br>
CLASSE : L3-GLSI-C</p>

<p class="annee">Année académique 2026-2027</p>

</div>

<div style="page-break-after: always;"></div>

## Introduction

Dans les TP précédents, nous avons installé séparément le DHCP (Kea), le DNS, SSH, RDP et VNC/noVNC. Dans ce TP de synthèse, nous les avons fait fonctionner ensemble pour la PME fictive SMARTTECH, dont le domaine interne est `glsi.lan`, autour d'un nouveau service : le partage de fichiers SMB/Samba.

Le travail avait trois objectifs :

- intégrer les services sur un même réseau, avec des noms DNS au lieu d'adresses ;
- automatiser les tâches répétitives : un fichier YAML décrit les droits, un script les applique, et des scripts PowerShell configurent puis remettent en état le PC Windows ;
- prouver par des tests automatiques que tout fonctionne, en une seule commande lancée depuis le client Linux.

Le « portail web intégré » du titre correspond à l'accès au bureau de srv depuis un simple navigateur, grâce à noVNC, à l'adresse `http://bureau.glsi.lan:6080/vnc.html`.

Tous les fichiers de configuration, les scripts et les tests sont versionnés dans le dépôt Git du binôme (branche `tp-synthese`). Aucun mot de passe n'y figure.

## Architecture et plan d'adressage

### Les machines et leurs rôles

| Machine | Système | Rôle |
|---|---|---|
| PC-WIN | PC physique Windows 11 de Cheikh | hôte VirtualBox ; serveur SMB du partage `Direction` ; client DNS (règle NRPT), SSH, RDP, noVNC et SMB |
| srv | VM Ubuntu 26.04 (Desktop) | serveur DHCP (Kea), DNS (BIND9), SSH, RDP (xrdp), VNC + noVNC, Samba |
| cli-linux | VM Ubuntu Server 26.04 | client DHCP, DNS, SSH et SMB/CIFS ; lance les tests automatisés |
| Kali (Moustapha) | PC de Moustapha | poste d'administration, sur le même réseau que la première carte de srv (enp0s3, pont) : connexion SSH à srv pour taper les commandes |

**Organisation du binôme.** Cheikh travaillait sur son PC (VirtualBox, Windows et consoles des VM). Moustapha s'est connecté en SSH depuis sa machine Kali à srv pour taper les commandes de configuration. La Kali est sur le même réseau que la première carte de srv (enp0s3, en pont sur le partage de connexion) : c'est par ce réseau que passe la connexion SSH.

Une même machine peut être serveur pour un service et client pour un autre. PC-WIN, par exemple, partage le dossier `Direction` (serveur SMB) tout en accédant aux partages Samba de srv (client SMB).

### Schéma

![](images/00-schema-architecture.png)

*Figure 1 : schéma de l'architecture*

Le réseau « hôte uniquement » de VirtualBox n'existe que sur un seul PC. Comme PC-WIN doit avoir l'adresse 192.168.56.1 sur ce réseau, les deux VM tournent dans le VirtualBox du PC de Cheikh.

### Plan d'adressage

| Machine | Nom DNS | Adresse | Obtention |
|---|---|---|---|
| PC-WIN | pc-win.glsi.lan | 192.168.56.1 | carte hôte uniquement de VirtualBox (fixe) |
| srv | srv.glsi.lan | 192.168.56.10 | fixe, profil NetworkManager `hote-uniquement` |
| cli-linux | cli-linux.glsi.lan | 192.168.56.50 | DHCP Kea, réservation par adresse MAC |
| clients dynamiques | — | 192.168.56.100 à .200 | plage Kea |
| alias | fichiers.glsi.lan, bureau.glsi.lan | CNAME vers srv.glsi.lan. | BIND9 |

Le réseau 192.168.56.0/24 n'a pas de passerelle : Kea ne distribue pas d'option `routers`. Seul srv a accès à Internet, par sa carte en pont (enp0s3). Les adresses de cette carte et du Wi-Fi de PC-WIN changent d'un réseau à l'autre (172.20.10.13 pour srv le jour du TP) : elles n'apparaissent dans aucun fichier de configuration.

### Écarts avec l'énoncé

- **srv** est une nouvelle VM Ubuntu Desktop installée sur le PC de Cheikh, et pas la VM serveur des TP précédents. Celle-ci était sur un autre PC, donc sur un autre réseau hôte uniquement.
- **La connexion Internet**, un partage de connexion de téléphone, était lente. Nous avons donc installé les paquets avec `--no-install-recommends` et utilisé un bureau léger (IceWM) pour les sessions RDP et VNC. noVNC et websockify ont été récupérés depuis GitHub. Pendant l'installation des paquets, la carte 1 de srv a été passée provisoirement en NAT.
- **Kea** enregistre ses baux dans un fichier (`memfile`) et non dans MariaDB comme au TP DHCP : ce TP ne demande pas de base de données, et ce choix évite d'avoir un mot de passe de base à protéger.

### Matrice des droits

La matrice est décrite dans `spec/matrice-droits.yaml`. C'est la seule source de vérité : le script d'automatisation et les tests la lisent tous les deux.

| Utilisateur | Groupes | projets | direction (chiffré) | homes |
|---|---|---|---|---|
| bouki | glsi | écriture | aucun | son dossier uniquement |
| toto | glsi | écriture | aucun | son dossier uniquement |
| dg | glsi, direction | écriture | écriture | son dossier uniquement |

```yaml
groupes:
  - glsi
  - direction
utilisateurs:
  - nom: bouki
    groupes: [glsi]
  - nom: toto
    groupes: [glsi]
  - nom: dg
    groupes: [glsi, direction]
partages:
  - nom: projets
    chemin: /srv/samba/projets
    acces:
      - qui: "@glsi"
        droit: ecriture
  - nom: direction
    chemin: /srv/samba/direction
    chiffrement: obligatoire
    acces:
      - qui: "@direction"
        droit: ecriture
```

Pour chaque partage, le script crée deux groupes Unix : `smb_<partage>_acces` (tous ceux qui ont un droit) et `smb_<partage>_ecriture` (ceux qui peuvent écrire). Le fichier `smb.conf` s'appuie seulement sur ces groupes. Il n'a donc pas besoin d'être modifié quand on ajoute un utilisateur ou une règle de lecture dans la matrice.

## Étape 1 : réseau VirtualBox et adresse fixe de srv

Sur le PC de Cheikh, la carte hôte uniquement de VirtualBox a l'adresse 192.168.56.1/24, et son serveur DHCP intégré a été désactivé : seul Kea doit distribuer des adresses sur ce réseau. Les deux VM ont leur carte 2 sur cette même carte hôte uniquement. La carte 1 de srv est en pont sur le Wi-Fi.

Sur srv, l'adresse fixe a été posée avec NetworkManager :

```bash
sudo nmcli con add type ethernet ifname enp0s8 con-name hote-uniquement \
  ipv4.method manual ipv4.addresses 192.168.56.10/24 ipv4.never-default yes \
  ipv4.dns 192.168.56.10 ipv4.dns-search glsi.lan ipv6.method disabled connection.autoconnect yes
sudo nmcli con up hote-uniquement
sudo hostnamectl set-hostname srv
```

L'option `never-default` empêche cette carte de créer une route par défaut : Internet ne passe que par le pont.

![](images/04-srv-reseau.png)

*Figure 2 : srv avec enp0s8 en 192.168.56.10, une seule route par défaut, nom srv.glsi.lan*

## Étape 2 : déploiement des configurations

Les fichiers de configuration sont écrits dans le dépôt (`configs/`), puis copiés vers `/etc` par le script `scripts/deployer-configs.sh`. Pour chaque service, ce script :

1. sauvegarde l'ancien fichier dans `/root/tp-glsi-sauvegardes/<date>/` ;
2. copie le nouveau ;
3. le **vérifie** avec l'outil du service (`kea-dhcp4 -t`, `named-checkconf` et `named-checkzone`, `testparm`, `sshd -t`) ;
4. recharge le service seulement si la vérification passe. Sinon, il remet l'ancien fichier.

Une faute de frappe ne peut donc pas arrêter un service.

## Étape 3 : DHCP avec Kea

Points importants de `configs/kea/kea-dhcp4.conf` :

- `"interfaces": [ "enp0s8" ]` : Kea n'écoute que sur la carte hôte uniquement, **jamais sur la carte en pont**. C'est la règle absolue de l'énoncé ;
- `service-sockets-*` : si enp0s8 n'est pas encore prête au démarrage, Kea réessaie au lieu d'abandonner ;
- `authoritative: true` : Kea est le seul serveur du réseau et répond NAK aux demandes d'adresses qu'il ne connaît pas ;
- options distribuées : DNS 192.168.56.10, domaine et domaine de recherche `glsi.lan` ;
- bail de 3600 s, renouvellement (T1) à 900 s, recherche d'un autre serveur (T2) à 1800 s ;
- plage 192.168.56.100 à .200 ; réservation de 192.168.56.50 pour la MAC `08:00:27:37:ef:23` de cli-linux, en dehors de la plage pour qu'aucun autre client ne la reçoive.

![](images/05-kea-deploiement.png)

*Figure 3 : déploiement de Kea et écoute sur enp0s8 uniquement*

Côté cli-linux (Ubuntu Server), netplan configure enp0s8 en DHCP avec `use-domains: true` : sans cette option, systemd-networkd ignore le domaine envoyé par le serveur.

![](images/05-cli-bail-kea.png)

*Figure 4 : cli-linux reçoit 192.168.56.50 de Kea (SERVER_ADDRESS=192.168.56.10) avec le domaine glsi.lan*

![](images/05-kea-journal-bail.png)

*Figure 5 : journal de Kea, bail 192.168.56.50 attribué à la MAC de cli-linux*

![](images/05-kea-leases-csv.png)

*Figure 6 : fichier des baux /var/lib/kea/kea-leases4.csv*

Le fichier des baux contient plusieurs lignes pour la même adresse : Kea en ajoute une à chaque attribution, renouvellement ou libération. Les lignes à durée 0 et à l'état 3 correspondent aux baux libérés pendant les redémarrages de cli-linux. La dernière ligne est le bail actif.

## Étape 4 : DNS avec BIND9

`named.conf.options` limite l'écoute à 127.0.0.1 et 192.168.56.10. Les requêtes et la récursion ne sont autorisées que pour le réseau 192.168.56.0/24, pour ne pas faire de srv un résolveur ouvert. Les transferts de zone sont interdits (`allow-transfer { none; }`).

Deux zones sont déclarées dans `named.conf.local` :

- `glsi.lan` : SOA et NS vers `srv.glsi.lan.`, enregistrements A de srv, pc-win et cli-linux, et alias `fichiers` et `bureau` en CNAME vers `srv.glsi.lan.` ;
- `56.168.192.in-addr.arpa` : enregistrements PTR pour .1, .10 et .50.

Nous avons respecté les règles du cours : point final sur les noms absolus, serial au format AAAAMMJJnn, pas de CNAME à l'apex. Nous avons aussi choisi `.lan` et non `.local`, réservé au mDNS.

![](images/06-dns-deploiement.png)

*Figure 7 : vérification et chargement des deux zones*

![](images/06-dns-ss53.png)

*Figure 8 : named écoute seulement sur 127.0.0.1 et 192.168.56.10*

![](images/06-dig-srv-aa.png)

*Figure 9 : réponse faisant autorité (drapeau aa) pour srv.glsi.lan*

![](images/06-dig-bureau.png)

*Figure 10 : l'alias bureau.glsi.lan renvoie vers srv.glsi.lan*

![](images/06-dig-inverse.png)

*Figure 11 : résolution inverse de 192.168.56.50*

Pour vérifier le piège du point final, nous avons retiré le point du NS sur une copie de la zone. BIND ajoute alors l'origine au nom, qui devient `srv.glsi.lan.glsi.lan`, et refuse la zone :

![](images/06-erreur-point-final.png)

*Figure 12 : erreur volontaire, point final oublié sur le NS*

![](images/06-cli-resolution.png)

*Figure 13 : résolutions depuis cli-linux (nom court, pc-win, alias, inverse)*

## Étape 5 : résolution des noms glsi.lan sous Windows (NRPT)

Windows n'utilise pas srv comme DNS général. Une règle NRPT envoie **seulement** les noms en `.glsi.lan`, et ceux de la zone inverse, vers 192.168.56.10. Le reste passe par le DNS du Wi-Fi, et Windows garde Internet.

```powershell
Add-DnsClientNrptRule -Namespace ".glsi.lan" -NameServers "192.168.56.10" -Comment "TP-GLSI"
Add-DnsClientNrptRule -Namespace ".56.168.192.in-addr.arpa" -NameServers "192.168.56.10" -Comment "TP-GLSI"
```

![](images/07-nrpt-regles.png)

*Figure 14 : les deux règles NRPT*

![](images/07-resolve-dnsname.png)

*Figure 15 : Windows résout srv, l'alias bureau et l'adresse de cli-linux*

Il faut tester avec `Resolve-DnsName` : `nslookup` interroge directement le DNS de la carte et ignore la NRPT.

## Étape 6 : SSH par clé uniquement

Des clés ed25519 ont été créées sur cli-linux et sur Windows, puis ajoutées dans `~/.ssh/authorized_keys` de l'administrateur de srv. La clé de cli-linux n'a pas de phrase de passe, parce que les tests automatiques doivent pouvoir se connecter seuls.

Le fichier `configs/ssh/sshd_config.d/10-glsi.conf` impose `AuthenticationMethods publickey`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no` et `PermitRootLogin no`. Le préfixe `10-` le fait lire avant un éventuel `50-cloud-init.conf` : pour sshd, la première valeur lue gagne.

Pour ne pas nous verrouiller dehors, nous avons copié les clés avant de couper les mots de passe, vérifié avec `sshd -t`, gardé une session ouverte et testé une 2e connexion.

![](images/08-ssh-deploiement.png)

*Figure 16 : clés autorisées et déploiement de la configuration SSH*

![](images/08-ssh-windows.png)

*Figure 17 : connexion par clé depuis Windows*

![](images/08-ssh-mdp-refuse.png)

*Figure 18 : depuis cli-linux, connexion par clé acceptée et mot de passe refusé*

## Étape 7 : RDP et noVNC par le nom bureau.glsi.lan

**RDP.** xrdp a été installé avec xorgxrdp. Les connexions RDP utilisent un compte dédié, `employe`, dont le fichier `~/.xsession` lance une session IceWM avec son propre bus D-Bus.

**VNC et noVNC.** Le serveur TigerVNC tourne sur le display :2 avec `-localhost yes` : le port 5902 n'est joignable que depuis srv. websockify, lancé par le service systemd `novnc.service`, publie l'interface noVNC sur `192.168.56.10:6080` et relaie vers le VNC local.

![](images/11-ports-bureau.png)

*Figure 19 : xrdp sur 3389, VNC sur 127.0.0.1:5902 seulement, noVNC sur 192.168.56.10:6080*

![](images/11-mstsc-bureau.png)

*Figure 20 : connexion Bureau à distance vers bureau.glsi.lan*

![](images/11-xrdp-login-employe.png)

*Figure 21 : écran de connexion xrdp avec le compte employe*

![](images/11-rdp-bureau-icewm.png)

*Figure 22 : bureau IceWM ouvert en RDP*

![](images/11-rdp-xterm.png)

*Figure 23 : terminal de la session RDP (srv, employe)*

![](images/11-novnc-page.png)

*Figure 24 : page noVNC sur bureau.glsi.lan:6080*

![](images/11-novnc-motdepasse.png)

*Figure 25 : saisie du mot de passe VNC*

![](images/11-novnc-bureau.png)

*Figure 26 : bureau de srv affiché dans le navigateur*

Le bandeau rouge de noVNC rappelle que la page est servie en HTTP. Sur notre réseau isolé, c'est acceptable. En production, il faudrait un certificat TLS.

## Étape 8 : Samba sur srv

Points importants de `configs/samba/smb.conf` :

- `interfaces = 127.0.0.1 192.168.56.10/24`, `bind interfaces only = yes`, `hosts allow = 127.0.0.1 192.168.56.0/24` et `hosts deny = ALL` : Samba est limité au réseau hôte uniquement ;
- `smb ports = 445` et `disable netbios = yes` : SMB direct sur TCP 445 seulement ;
- `server min protocol = SMB3` et `server signing = mandatory` ;
- `map to guest = never` et `restrict anonymous = 2` : aucun invité, aucun accès anonyme ;
- `[projets]` et `[direction]` : `valid users` et `write list` reposent sur les groupes dérivés, et `[direction]` exige le chiffrement (`server smb encrypt = required`) ;
- `[homes]` : `valid users = %S`, chaque utilisateur n'accède qu'à son propre dossier.

Les droits Unix forment une 2e barrière : chaque dossier appartient à `root:smb_<partage>_acces` en mode `2770`, donc rien pour les autres, et le bit setgid fait hériter le groupe aux nouveaux fichiers.

![](images/09-samba-deploiement.png)

*Figure 27 : déploiement de smb.conf après vérification par testparm*

![](images/09-samba-ss445.png)

*Figure 28 : smbd n'écoute que sur 127.0.0.1:445 et 192.168.56.10:445*

![](images/09-comptes-groupes.png)

*Figure 29 : comptes Samba, groupes des utilisateurs et droits des dossiers*

![](images/09-samba-securite.png)

*Figure 30 : chiffrement exigé sur direction, signature obligatoire, SMB3 minimum*

## Étape 9 : partage Direction sur PC-WIN et montage permanent sur cli-linux

Le script `windows/config-pcwin.ps1` configure le PC Windows :

- il sauvegarde l'état initial, pour la remise en état ;
- il vérifie que SMBv1 est désactivé ;
- il crée le groupe local `GRP_Direction` et l'utilisateur `direction_smb`. Le mot de passe est demandé à l'écran : il n'est jamais écrit dans le script ;
- il crée le dossier `C:\Partages\Direction` et pose les droits **NTFS** (Administrateurs et SYSTEM en contrôle total, `GRP_Direction` en modification), puis les droits de **partage** (mêmes groupes, sans « Tout le monde ») ;
- il ajoute les règles de pare-feu pour TCP 445 et le ping depuis 192.168.56.0/24, **sur tous les profils**, car la carte hôte uniquement est classée « Public » ;
- il vérifie les règles NRPT.

Le script utilise les SID des groupes Windows, pour fonctionner quelle que soit la langue du système. Il est relançable : le 2e passage n'affiche que des `[OK]`.

![](images/10-win-script-passage1.png)

*Figure 31 : premier passage du script PowerShell (mot de passe masqué)*

![](images/10-win-script-passage2.png)

*Figure 32 : deuxième passage, rien n'est recréé*

Sur cli-linux, les identifiants sont dans `/etc/cifs-credentials/pcwin-direction`, en `600` root. Le montage permanent est décrit par une ligne de `/etc/fstab` : `vers=3.1.1`, `_netdev`, `nofail` et `x-systemd.automount`. Avec cette dernière option, le partage est monté au premier accès, quand le réseau et le DNS sont prêts.

![](images/10-cli-credentials.png)

*Figure 33 : fichier d'identifiants protégé (600, root)*

![](images/10-cli-montage-permanent.png)

*Figure 34 : montage automatique de //pc-win.glsi.lan/Direction en SMB 3.1.1 signé (Dialect 0x311 signed)*

![](images/10-win-fichier-test.png)

*Figure 35 : le fichier écrit depuis cli-linux apparaît dans `C:\Partages\Direction`*

## Étape 10 : automatisation à partir de la matrice

Le script `scripts/appliquer-matrice.sh` lit la matrice avec `scripts/lire-matrice.py` (qui valide aussi le YAML), puis :

1. crée les groupes métier et les groupes dérivés s'ils manquent ;
2. crée les dossiers des partages et remet leurs droits ;
3. crée les utilisateurs s'ils manquent (shell `nologin`, ce sont des comptes de partage) et met leurs groupes en accord avec la matrice ;
4. crée les comptes Samba manquants. Le mot de passe est généré une seule fois, rangé dans `/root/tp-glsi-secrets/` (600) et passé à `smbpasswd -s` par l'entrée standard, jamais dans la ligne de commande ;
5. vérifie `smb.conf` avec `testparm` et recharge Samba.

Chaque action est précédée d'un test (`getent`, `id`, `pdbedit`) : le script est **idempotent**.

![](images/09-matrice-passage1.png)

*Figure 36 : premier passage, création des groupes, dossiers et comptes*

![](images/09-matrice-passage2.png)

*Figure 37 : deuxième passage, tout est déjà en place (idempotence)*

**Ajout d'un utilisateur.** Pour vérifier la chaîne complète, nous avons ajouté l'utilisatrice `awa` (groupe `glsi`) dans la matrice, sans toucher aux scripts. Le script n'a créé qu'elle, et les tests sont passés de 49 à 53, avec 4 nouvelles lignes générées automatiquement :

![](images/14-ajout-awa.png)

*Figure 38 : le script crée seulement awa, le reste est inchangé*

![](images/14-tests-53.png)

*Figure 39 : 53/53 tests réussis, dont les 4 lignes d'awa*

## Étape 11 : preuve du chiffrement par tcpdump

Nous avons déposé, depuis cli-linux et avec le compte dg, un fichier contenant la phrase `SMARTTECH-CONFIDENTIEL-DIRECTION` sur le partage direction, en capturant le trafic sur srv.

**Avant** : le chiffrement de direction est retiré (paramètre en commentaire, valeur `default`). La phrase est lisible dans la capture.

![](images/13-chiffrement-retire.png)

*Figure 40 : chiffrement retiré sur direction pour la capture « avant »*

![](images/13-capture-avant.png)

*Figure 41 : capture avant, 32 paquets, la phrase apparaît en clair*

**Après** : la configuration versionnée est redéployée (`required`). Avec le même nombre de paquets, la phrase n'apparaît plus : `grep` ne trouve rien (code 1).

![](images/13-capture-apres.png)

*Figure 42 : capture après, 32 paquets, la phrase est introuvable*

Vue depuis Windows, la connexion au partage direction est chiffrée, et celle à projets ne l'est pas :

![](images/13-getsmbconnection.png)

*Figure 43 : Get-SmbConnection, SMB 3.1.1, Encrypted True sur direction*

Quand une session SMB3 est chiffrée, Windows affiche `Signed False` : le chiffrement AES-GCM garantit déjà l'intégrité des messages.

Les fichiers `.pcap` ne sont pas mis dans le dépôt, car ils contiennent l'échange d'authentification NTLM.

## Étape 12 : tests automatisés

Le script `tests/run-tests.sh` se lance depuis cli-linux avec une seule commande :

```bash
sudo ./tests/run-tests.sh
```

Il récupère sur srv la matrice à jour et les mots de passe de test (par scp avec la clé SSH), puis vérifie :

| Section | Ce qui est vérifié |
|---|---|
| 1. DHCP | adresse .50 obtenue dynamiquement, bail donné par 192.168.56.10, DNS et domaine reçus |
| 2. DNS | 3 A, 2 CNAME, 3 PTR, drapeau aa, nom court, alias bureau |
| 3. SSH | connexion par clé acceptée, mot de passe refusé |
| 4. Ports | 22, 53, 445, 3389, 6080 ouverts ; 139 et 5902 fermés ; RDP et noVNC via bureau.glsi.lan ; 445 sur pc-win |
| 5. Matrice | une ligne par utilisateur et par partage, **générée depuis le YAML** : écriture, lecture ou refus ; et les homes |
| 6. Invité | connexion anonyme, liste anonyme et compte guest refusés |
| 7. Chiffrement | `server smb encrypt = required` sur srv ; capture : contenu lisible sur projets (témoin), illisible sur direction |
| 8. Montage | Direction monté depuis pc-win.glsi.lan, écriture possible, identifiants en 600 root |

Les mots de passe ne passent jamais en ligne de commande : chaque test SMB utilise un fichier d'authentification temporaire en `600`, supprimé à la fin. Le code de sortie du script est égal au nombre d'échecs.

![](images/12-tests-bilan.png)

*Figure 44 : fin du rapport de tests, 49/49 tests réussis*

**Rapport de tests complet** (fichier `tests/resultats/rapport-20261214-225102.txt`) :

```
Tests TP synthese SMARTTECH - 14/12/2026 22:51:02 - machine cli-linux

== Recuperation de la matrice et des secrets depuis srv
  matrice et secrets a jour

== 1. Adresse et DNS recus par DHCP
  carte : enp0s8
  [PASS] adresse 192.168.56.50/24 sur enp0s8
  [PASS] adresse obtenue dynamiquement (bail DHCP)
  [PASS] bail fourni par le serveur 192.168.56.10
  [PASS] DNS recu : 192.168.56.10
  [PASS] domaine recu : glsi.lan

== 2. Resolutions DNS (serveur 192.168.56.10)
  [PASS] A    srv.glsi.lan -> 192.168.56.10
  [PASS] A    pc-win.glsi.lan -> 192.168.56.1
  [PASS] A    cli-linux.glsi.lan -> 192.168.56.50
  [PASS] CNAME fichiers.glsi.lan -> srv.glsi.lan.
  [PASS] CNAME bureau.glsi.lan -> srv.glsi.lan.
  [PASS] PTR  192.168.56.10 -> srv.glsi.lan.
  [PASS] PTR  192.168.56.1 -> pc-win.glsi.lan.
  [PASS] PTR  192.168.56.50 -> cli-linux.glsi.lan.
  [PASS] reponse faisant autorite (drapeau aa)
  [PASS] nom court 'srv' resolu par le systeme
  [PASS] bureau.glsi.lan resolu par le systeme -> 192.168.56.10

== 3. SSH par cle uniquement
  [PASS] connexion par cle a cheikhouna@srv.glsi.lan
  [PASS] mot de passe refuse (publickey seulement)

== 4. Ports
  [PASS] port 22 ouvert sur srv.glsi.lan
  [PASS] port 53 ouvert sur srv.glsi.lan
  [PASS] port 445 ouvert sur srv.glsi.lan
  [PASS] port 3389 ouvert sur srv.glsi.lan
  [PASS] port 6080 ouvert sur srv.glsi.lan
  [PASS] port 139 ferme sur srv.glsi.lan
  [PASS] port 5902 ferme sur srv.glsi.lan
  [PASS] RDP joignable par bureau.glsi.lan:3389
  [PASS] noVNC repond sur http://bureau.glsi.lan:6080/vnc.html
  [PASS] port 445 ouvert sur pc-win.glsi.lan

== 5. Matrice des droits (tests generes depuis /home/cheikhouna/tp-synthese-glsi/spec/matrice-droits.yaml)
  [PASS] bouki sur projets : ecriture
  [PASS] bouki sur direction : refuse (NT_STATUS_ACCESS_DENIED)
  [PASS] bouki sur bouki : ecriture
  [PASS] bouki sur toto : refuse (NT_STATUS_ACCESS_DENIED)
  [PASS] toto sur projets : ecriture
  [PASS] toto sur direction : refuse (NT_STATUS_ACCESS_DENIED)
  [PASS] toto sur toto : ecriture
  [PASS] toto sur bouki : refuse (NT_STATUS_ACCESS_DENIED)
  [PASS] dg sur projets : ecriture
  [PASS] dg sur direction : ecriture
  [PASS] dg sur dg : ecriture
  [PASS] dg sur bouki : refuse (NT_STATUS_ACCESS_DENIED)

== 6. Refus de l'acces invite / anonyme
  [PASS] anonyme refuse sur projets (NT_STATUS_ACCESS_DENIED)
  [PASS] liste anonyme des partages refusee
  [PASS] compte guest refuse

== 7. Chiffrement du partage direction
  [PASS] smb.conf de srv : server smb encrypt = required sur direction
  [PASS] temoin : contenu lisible dans la capture sur projets (1 paquet(s))
  [PASS] contenu illisible dans la capture sur direction (chiffre)

== 8. Montage permanent du partage Direction de PC-WIN
  [PASS] //pc-win.glsi.lan/Direction monte sur /mnt/direction
  [PASS] ecriture possible dans /mnt/direction
  [PASS] identifiants proteges : /etc/cifs-credentials/pcwin-direction (600, root)

== BILAN : 49/49 tests reussis, 0 echec(s)
```

## Sécurité et gestion des secrets

Aucun mot de passe n'est dans le dépôt, dans les captures ou dans ce rapport.

| Secret | Emplacement | Protection |
|---|---|---|
| mots de passe Samba (bouki, toto, dg) | `/root/tp-glsi-secrets/smb-utilisateurs.secrets` sur srv | `600` root ; copie `600` chez l'administrateur pour les tests |
| identifiants du partage Direction | `/etc/cifs-credentials/pcwin-direction` sur cli-linux | `600` root |
| mot de passe de `direction_smb` | demandé à l'écran par le script PowerShell | jamais écrit dans un fichier |
| clés SSH privées | `~/.ssh/` de chaque client | jamais copiées |

Le fichier `.gitignore` exclut les fichiers `*.secrets`, `*.credentials` et les captures `*.pcap`.

## Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|---|---|---|
| cli-linux reçoit 192.168.56.103, donnée par 192.168.56.100 | le serveur DHCP intégré de VirtualBox répondait sur le réseau hôte uniquement | désactivation du DHCP de VirtualBox, puis suppression du bail et nouvelle demande sur cli-linux |
| `kea-dhcp4 -t` : « Unable to open file /etc/kea/kea-dhcp4.conf » | AppArmor refuse à Kea la capacité `dac_override` ; le dossier `/etc/kea` appartient à `_kea` (750) | fichier installé en `640 root:_kea` et vérification lancée en tant que `_kea` (`runuser -u _kea`) |
| les deux VM utilisaient 192.168.56.10 | l'Ubuntu Server de Cheikh avait été le serveur d'un TP précédent | adresse retirée ; cli-linux passée en DHCP (netplan) |
| Internet très lent, index apt en échec | partage de connexion du téléphone | miroir sénégalais, carte 1 de srv en NAT pendant l'installation, paquets réduits (`--no-install-recommends`, IceWM) |
| Windows : « REMOTE HOST IDENTIFICATION HAS CHANGED » | une ancienne machine avait déjà l'adresse 192.168.56.10 | empreinte vérifiée sur srv (`ssh-keygen -lf`), puis `ssh-keygen -R 192.168.56.10` |
| `Add-DnsClientNrptRule` : accès refusé (WIN32 5) | PowerShell non lancé en administrateur | relance en tant qu'administrateur |
| le terminal ne s'ouvre pas dans la session IceWM | le terminal par défaut était celui de GNOME | `update-alternatives --set x-terminal-emulator /usr/bin/xterm` |
| tcpdump : « Permission denied » sur `/tmp/avant.pcap` | ancien fichier dans `/tmp`, et tcpdump abandonne les droits root | suppression du fichier et option `-Z root` |
| après un redémarrage, cli-linux n'a plus d'adresse ; srv et Windows gardent la leur | srv et Windows ont une adresse fixe, cli-linux dépend de Kea. Au démarrage de srv, Kea partait avant que la carte enp0s8 existe et s'arrêtait (journal : « interface 'enp0s8' doesn't exist in the system ») ; le premier fichier systemd, qui n'attendait que `network-online.target`, n'a pas suffi | fichier systemd `attente-reseau.conf` : Kea attend la carte enp0s8 (`sys-subsystem-net-devices-enp0s8.device`) et se relance en cas d'échec (`Restart=on-failure`) ; vérifié par un redémarrage de srv : Kea écoute sur enp0s8 sans erreur |
| cli-linux reçoit 192.168.56.100 au lieu de .50 | Kea gardait le bail .50 au nom d'un autre identifiant client de la même carte, et donnait donc une adresse de la plage | Kea arrêté, baux .50 et .100 supprimés de `/var/lib/kea/kea-leases4.csv` (en tant que `_kea`), puis nouveau bail : .50 |
| Kali : « Too many authentication failures » | le client SSH essayait toutes ses clés ; srv coupe au 3e échec (`MaxAuthTries 3`) avant la bonne clé | `ssh -i ~/.ssh/tp_ssh -o IdentitiesOnly=yes` (ou un bloc `Host srv` dans `~/.ssh/config`) |
| Kali : « No route to host » | srv avait changé d'adresse sur le partage de connexion | nouvelle adresse lue sur srv (`ip -br a show enp0s3`) |
| tests : « scp: open local ... Permission denied » | le dossier temporaire du script appartenait à root (700), alors que scp tourne avec le compte normal | `chown "$USR" "$TMP"` dans le script |

![](images/05-pb-dhcp-virtualbox.png)

*Figure 45 : adresse donnée par le DHCP de VirtualBox (SERVER_ADDRESS=192.168.56.100)*

Message relevé lors du problème AppArmor :

```
apparmor="DENIED" operation="capable" class="cap" profile="kea-dhcp4" ... capname="dac_override"
apparmor="DENIED" operation="capable" class="cap" profile="kea-dhcp4" ... capname="dac_read_search"
```

![](images/12-pb-tests-scp.png)

*Figure 46 : premier lancement des tests, échec de la synchronisation (corrigé ensuite)*

## Remise en état du PC Windows

Le script `windows/reset-pcwin.ps1` défait tout ce que `config-pcwin.ps1` a créé, en s'appuyant sur l'état sauvegardé au premier lancement :

- il supprime le partage `Direction`, le dossier, l'utilisateur `direction_smb` et le groupe `GRP_Direction`, s'ils n'existaient pas avant ;
- il supprime les règles de pare-feu et les règles NRPT marquées `TP-GLSI` ;
- il supprime les lecteurs réseau et les identifiants mémorisés vers glsi.lan ;
- il laisse SMBv1 désactivé : il était déjà désactivé avant le TP, et c'est un protocole vulnérable.

Ce script sera lancé après la démonstration, en PowerShell administrateur :

```powershell
powershell -ExecutionPolicy Bypass -File .\reset-pcwin.ps1
```

## Conclusion

Ce TP nous a permis de faire travailler ensemble les services des TP précédents sur un réseau unique.

- **Kea** distribue l'adresse réservée, le DNS et le domaine, sans jamais écouter sur la carte en pont.
- **BIND9** résout les noms directs, inverses et les alias.
- **Windows** n'interroge srv que pour glsi.lan, grâce à la NRPT.
- **SSH** n'accepte que les clés.
- **RDP et noVNC** sont joignables par `bureau.glsi.lan`.

Le partage de fichiers fonctionne dans les deux sens : Samba sur srv, avec SMB3, signature obligatoire, chiffrement de direction et aucun accès invité, et le partage Direction de Windows monté en permanence sur cli-linux.

L'automatisation repose sur un seul fichier YAML : ajouter un utilisateur se fait en deux lignes, et le script et les tests suivent sans modification. Les 49 tests passent en une seule commande, et la capture avant/après montre concrètement l'effet du chiffrement.

Les principales difficultés ne venaient pas des services eux-mêmes. Elles venaient de l'environnement : un DHCP VirtualBox resté actif, AppArmor, une connexion Internet lente et des droits de fichiers. Chacune a été corrigée et reportée dans les scripts du dépôt.

## Annexe : contenu du dépôt

```
configs/kea/kea-dhcp4.conf              DHCP Kea (enp0s8 uniquement, réservation .50)
configs/bind/named.conf.options         options BIND9
configs/bind/named.conf.local           déclaration des zones
configs/bind/zones/db.glsi.lan          zone directe
configs/bind/zones/db.192.168.56        zone inverse
configs/samba/smb.conf                  Samba (projets, direction, homes)
configs/ssh/sshd_config.d/10-glsi.conf  SSH par clé uniquement
configs/netplan/cli-linux.yaml          réseau de cli-linux
configs/systemd/novnc.service           noVNC sur 192.168.56.10:6080
configs/systemd/kea-dhcp4-server.service.d/attente-reseau.conf  Kea attend la carte enp0s8 au démarrage
configs/xrdp/xsession.exemple           session IceWM pour RDP
configs/vnc/xstartup                    session IceWM pour VNC :2
configs/cli-linux/                      ligne fstab et modèle d'identifiants cifs
spec/matrice-droits.yaml                matrice des droits
scripts/lire-matrice.py                 lecture et validation du YAML
scripts/appliquer-matrice.sh            groupes, utilisateurs, comptes Samba, dossiers
scripts/deployer-configs.sh             copie, vérification et rechargement des services
windows/config-pcwin.ps1                configuration de PC-WIN
windows/reset-pcwin.ps1                 remise en état de PC-WIN
tests/run-tests.sh                      tests automatisés (une commande)
tests/config.env                        paramètres des tests (sans secret)
tests/resultats/                        rapports de tests
rapport/                                ce rapport et ses figures
```
