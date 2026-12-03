# Rapport de Travaux Pratiques — Services Réseaux Avancés

**DGI-ESP / UCAD — Licence 3 GLSI C — Année universitaire 2026-2027**

**Étudiants :**
- Moustapha FALL
- Cheikh Mbacké DIÈNE

---

## Introduction générale

Ce rapport présente les travaux pratiques du module Services Réseaux Avancés. Ils portent sur l'accès et le contrôle à distance (**SSH, RDP, VNC et noVNC**) et sur la configuration automatique des adresses IP (**DHCP**).

Pour chaque technologie, nous présentons le principe, l'environnement utilisé, les manipulations réalisées, les résultats obtenus et les difficultés rencontrées. Le TP SSH a été réalisé individuellement ; les autres TP ont été faits en binôme.

Plusieurs étapes des fiches ont dû être adaptées, car nous avons travaillé sur des versions récentes : Windows 11 26H2, Ubuntu 26.04 et TigerVNC 1.15. Ces adaptations sont expliquées dans chaque chapitre.

### Machines utilisées

Les rôles des machines changent d'un TP à l'autre.

| Machine | Système | Adresses relevées | Utilisation |
|---|---|---|---|
| Kali (PC de Moustapha) | Kali Linux | `192.168.1.35`, `192.168.43.141` | Client SSH, client RDP (Remmina), serveur xrdp, client VNC |
| DESKTOP-NU8PHI6 (PC de Cheikh) | Windows 11 Professionnel 26H2 | `192.168.43.70` (Wi-Fi), `192.168.56.101` (réseau hôte VirtualBox) | Serveur RDP, client RDP, client VNC et noVNC, hôte VirtualBox |
| `TPRx` (VM VirtualBox) | Ubuntu 26.04.1 LTS | `192.168.1.25`, `192.168.43.122` (accès par pont) ; `10.10.10.1` (ZeroTier) | Serveur SSH, VNC, noVNC et DHCP |
| VM « Ubuntu » (sur le PC de Cheikh) | Ubuntu | `192.168.56.104` (réseau privé hôte) | Machine affichée par le Bureau à distance de VirtualBox |
| VM `Lenovo` et `ubuntu-server` (sur le PC de Cheikh) | Ubuntu | `10.10.10.x` (réseau ZeroTier) | Clients DHCP |

Les adresses dépendent du réseau utilisé au moment de chaque TP : `192.168.1.0/24` pour SSH, `192.168.43.0/24` pour RDP, VNC et noVNC, `192.168.56.0/24` (réseau privé hôte de VirtualBox) pour la dernière partie du TP RDP, et `10.10.10.0/24` (réseau virtuel ZeroTier) pour le TP DHCP. Un premier essai RDP a aussi été fait sur un partage de connexion en `172.20.10.0/28` ; il est présenté à part (section 2.4).

## 1. SSH — Secure Shell

Ce TP a été réalisé individuellement. Toutes les manipulations présentées dans ce chapitre ont été faites sur mon propre environnement.

### 1.1 Présentation

**SSH (Secure Shell)** est un protocole qui permet d'ouvrir une session sur une machine distante à travers un canal chiffré. Il sert surtout à administrer des serveurs à distance, mais aussi à copier des fichiers (`scp`, `sftp`) et à faire passer d'autres flux réseau dans une connexion sécurisée : c'est le principe du **tunnel SSH**.

Le fonctionnement suit le modèle client-serveur :

- le **serveur** exécute le démon `sshd` et écoute par défaut sur le port **TCP 22** ;
- le **client** lance la commande `ssh` et ouvre la connexion ;
- les deux machines négocient d'abord le chiffrement, puis l'utilisateur s'authentifie, soit par **mot de passe**, soit par **clé publique**.

Sous Linux, l'implémentation la plus utilisée est **OpenSSH**. Sur Ubuntu, le serveur est fourni par le paquet `openssh-server` et le client par `openssh-client`.

### 1.2 Environnement de travail

| Élément | Serveur | Client |
|---|---|---|
| Machine | VM Ubuntu `TPRx` (VirtualBox) | Kali Linux (machine physique) |
| Système | Ubuntu 26.04.1 LTS | Kali Linux |
| Adresse IP | `192.168.1.25` | `192.168.1.35` |
| Utilisateur | `moustapha` | `moustapha` |
| Services | OpenSSH, Apache2, MariaDB | Client SSH, navigateur, client MariaDB |

Les deux machines étaient sur le même réseau local `192.168.1.0/24`. L'adresse du serveur a été relevée avec `ip a`. Celle du client apparaît dans les messages `Last login ... from 192.168.1.35` affichés par le serveur à chaque connexion.

### 1.3 Installation et vérification du serveur SSH

#### 1.3.1 Installation et activation

Sur le serveur `TPRx`, la fiche demande d'installer le paquet, puis d'activer et de démarrer le service :

```bash
sudo apt update
sudo apt install openssh-server
sudo systemctl enable ssh
sudo systemctl start ssh
```

`enable` active le démarrage automatique du service au lancement du système, et `start` le démarre immédiatement.

J'ai ensuite vérifié la version installée :

```bash
sudo apt policy openssh-server
```

![Version du paquet openssh-server installée](images/ssh/ssh_01_version_openssh.png)

*Figure 1 — Le paquet openssh-server est installé en version 1:10.2p1-2ubuntu3.8.*

#### 1.3.2 État du service

```bash
sudo service ssh status
```

![État du service SSH sur TPRx](images/ssh/ssh_02_statut_service.png)

*Figure 2 — Le service ssh est actif et activé au démarrage.*

Le résultat montre trois choses :

- `enabled` : le service démarre automatiquement avec le système ;
- `active (running)` : le service tourne ;
- `Server listening on 0.0.0.0 port 22` et `on :: port 22` : le serveur écoute en IPv4 et en IPv6.

La ligne `TriggeredBy: ssh.socket` s'explique par un changement d'Ubuntu : depuis la version 22.10, OpenSSH utilise par défaut l'**activation par socket** de systemd. C'est systemd qui ouvre le port 22, et `sshd` n'est lancé qu'à l'arrivée d'une connexion.

#### 1.3.3 Vérification du port 22

```bash
sudo netstat -anp | grep -w 22
```

![Port 22 en écoute sur le serveur](images/ssh/ssh_03_port_22.png)

*Figure 3 — Le port 22 est en écoute en IPv4 (0.0.0.0) et en IPv6 (::).*

L'état `LISTEN` sur `0.0.0.0:22` et `:::22` confirme que le port est ouvert sur toutes les interfaces. Le processus affiché est `1/systemd` et non `sshd`, ce qui est cohérent avec l'activation par socket décrite plus haut. La commande `sudo ss -tlnp | grep ':22'` donne le même résultat sans avoir besoin du paquet `net-tools`.

### 1.4 Connexion SSH depuis le client

J'ai d'abord relevé l'adresse IP du serveur :

```bash
ip a
```

![Adresse IP du serveur](images/ssh/ssh_04_ip_serveur.png)

*Figure 4 — L'interface enp0s3 de TPRx a l'adresse 192.168.1.25/24.*

Depuis Kali, je me suis connecté avec la syntaxe `ssh utilisateur@adresse` :

```bash
ssh moustapha@192.168.1.25
```

![Première connexion SSH depuis Kali](images/ssh/ssh_05_premiere_connexion.png)

*Figure 5 — Première connexion : vérification de l'empreinte du serveur, puis ouverture de la session.*

À la première connexion, le client ne connaît pas encore le serveur. Il affiche l'**empreinte** de sa clé d'hôte (`ED25519 key fingerprint is SHA256:...`) et demande une confirmation. Après la réponse `yes`, l'empreinte est enregistrée dans `~/.ssh/known_hosts`. Lors des connexions suivantes, le client compare l'empreinte reçue avec celle enregistrée : si elle change, il affiche un avertissement, ce qui protège contre l'usurpation du serveur.

La première saisie du mot de passe a été refusée (`Permission denied, please try again`) à cause d'une erreur de frappe. La deuxième a ouvert la session : l'invite passe de `moustapha@kali` à `moustapha@TPRx`, ce qui montre que les commandes s'exécutent désormais sur le serveur.

### 1.5 Authentification par clé publique

#### 1.5.1 Principe

Avec l'authentification par clé, l'utilisateur possède une **paire de clés** :

- la **clé privée** reste sur la machine qui initie la connexion et ne doit jamais être partagée ;
- la **clé publique** est copiée dans le fichier `~/.ssh/authorized_keys` du compte distant.

À la connexion, le serveur vérifie que le client détient bien la clé privée correspondant à une clé publique autorisée. Aucun mot de passe ne circule.

La fiche propose de générer la paire sur le serveur et d'envoyer la clé publique vers le client. J'ai appliqué le sens habituel : la paire est générée sur le client Kali, et la clé publique est installée sur le serveur `TPRx`. C'est ce sens qui permet au client de se connecter au serveur sans mot de passe. Mon binôme a testé le sens de la fiche dans son environnement, ce qui montre que le principe est le même dans les deux cas : c'est toujours la machine qui se connecte qui garde la clé privée.

#### 1.5.2 Génération de la paire de clés

Sur Kali :

```bash
ssh-keygen -t ed25519 -f ~/.ssh/tp_ssh
```

- `-t ed25519` choisit l'algorithme. La fiche laisse le choix entre RSA et Ed25519 ; Ed25519 produit des clés plus courtes avec un bon niveau de sécurité.
- `-f ~/.ssh/tp_ssh` donne un nom dédié au TP, pour ne pas écraser les clés existantes.

![Génération de la paire de clés Ed25519](images/ssh/ssh_06_generation_cle.png)

*Figure 6 — Création de la clé privée tp_ssh et de la clé publique tp_ssh.pub.*

`ssh-keygen` propose de protéger la clé privée par une **phrase de passe**. Si elle est définie, elle sera demandée à l'utilisation de la clé, ce qui protège la clé en cas de vol du fichier.

#### 1.5.3 Vérification des fichiers

```bash
ls /home/moustapha/.ssh/
```

![Contenu du dossier .ssh du client](images/ssh/ssh_07_dossier_ssh_client.png)

*Figure 7 — Les fichiers tp_ssh (clé privée) et tp_ssh.pub (clé publique) sont présents. Les autres fichiers correspondent à des usages antérieurs à ce TP.*

```bash
cat ~/.ssh/tp_ssh.pub
```

![Contenu de la clé publique](images/ssh/ssh_21_contenu_cle_publique.png)

*Figure 8 — La clé publique tient sur une ligne : type (ssh-ed25519), clé encodée, puis commentaire (moustapha@kali).*

C'est cette ligne qui sera ajoutée au fichier `authorized_keys` du serveur. Elle peut être diffusée sans risque, contrairement au fichier `tp_ssh`.

#### 1.5.4 Copie de la clé publique sur le serveur

```bash
ssh-copy-id -i ~/.ssh/tp_ssh.pub moustapha@192.168.1.25
```

`ssh-copy-id` se connecte au serveur avec le mot de passe, puis ajoute la clé publique à la fin du fichier `~/.ssh/authorized_keys` du compte `moustapha`. Il crée le dossier et le fichier s'ils n'existent pas, avec les bonnes permissions.

![Copie de la clé publique avec ssh-copy-id](images/ssh/ssh_08_copie_cle.png)

*Figure 9 — La clé est ajoutée sur le serveur (Number of key(s) added: 1).*

Sur le serveur, la présence du fichier `authorized_keys` le confirme :

```bash
ls .ssh/
```

![Fichier authorized_keys sur le serveur](images/ssh/ssh_09_authorized_keys_serveur.png)

*Figure 10 — Le fichier authorized_keys est présent dans le dossier .ssh de TPRx.*

OpenSSH refuse une clé si les permissions sont trop larges. Le dossier `~/.ssh` doit être en `700` et `authorized_keys` en `600`. `ssh-copy-id` applique ces droits automatiquement ; si on copie la clé à la main, il faut les régler soi-même avec `chmod`.

#### 1.5.5 Test de connexion

```bash
ssh moustapha@192.168.1.25
```

![Connexion sans saisie de mot de passe](images/ssh/ssh_10_connexion_par_cle.png)

*Figure 11 — La session s'ouvre sans demande de mot de passe.*

La session s'ouvre directement, sans demande de mot de passe : l'authentification par clé fonctionne.

Une remarque toutefois : cette commande ne précise pas la clé avec `-i`. Dans ce cas, le client SSH essaie ses fichiers par défaut (`id_rsa`, `id_ed25519`…). Pour être sûr que c'est bien la clé du TP qui est acceptée, j'ai refait le test en l'indiquant explicitement, comme le conseille `ssh-copy-id` (figure 9) :

```bash
ssh -i ~/.ssh/tp_ssh moustapha@192.168.1.25
```

![Connexion avec la clé tp_ssh](images/ssh/ssh_22_connexion_cle_tp_ssh.png)

*Figure 12 — Connexion avec -i ~/.ssh/tp_ssh : la session s'ouvre sans mot de passe.*

Les journaux du serveur confirment la méthode utilisée :

```bash
sudo journalctl -u ssh --since "2026-11-26" | grep Accepted
```

![Journal SSH du serveur](images/ssh/ssh_23_journal_cle.png)

*Figure 13 — Connexions acceptées depuis Kali (192.168.1.35) avec la méthode publickey.*

Chaque ligne indique `Accepted publickey for moustapha from 192.168.1.35`, suivie de l'empreinte `SHA256:u//PWseqDIXg...`. C'est exactement l'empreinte affichée lors de la génération de `tp_ssh` (figure 6). C'est donc bien la clé du TP qui authentifie les connexions.

### 1.6 Tunnel SSH

#### 1.6.1 Principe

Un tunnel SSH fait passer un autre protocole (HTTP, MySQL…) dans la connexion SSH. Avec l'option `-L` (redirection de port local), le client ouvre un port local ; tout ce qui arrive sur ce port est transporté dans la session SSH, puis remis par le serveur à l'adresse et au port indiqués.

```
navigateur (Kali) → 127.0.0.1:1024 → [ tunnel SSH, port 22 ] → TPRx → 127.0.0.1:80 (Apache)
```

Sur le réseau, on ne voit qu'une connexion SSH chiffrée vers le port 22. Cela permet d'atteindre un service qui n'est pas exposé directement, ou de protéger un protocole qui circule en clair.

#### 1.6.2 Installation du serveur web

Pour avoir un service à atteindre, j'ai installé Apache sur `TPRx` :

```bash
sudo apt install apache2
```

![Installation d'Apache sur le serveur](images/ssh/ssh_12_installation_apache.png)

*Figure 14 — Installation du paquet apache2 et de ses dépendances.*

Apache écoute sur le port 80 du serveur.

#### 1.6.3 Création du tunnel et test

Depuis Kali :

```bash
ssh -L 1024:127.0.0.1:80 moustapha@192.168.1.25
```

- `1024` : port ouvert sur le client. On peut choisir un port libre au-dessus de 1023 sans droits root, car seuls les ports inférieurs sont réservés à l'administrateur ;
- `127.0.0.1:80` : destination, vue **depuis le serveur**. Ici, `127.0.0.1` désigne donc `TPRx` lui-même, et non Kali ;
- `moustapha@192.168.1.25` : le serveur SSH qui sert d'intermédiaire.

![Ouverture du tunnel SSH](images/ssh/ssh_11_tunnel_http.png)

*Figure 15 — Session SSH ouverte avec la redirection du port local 1024.*

Le tunnel reste actif tant que cette session est ouverte. J'ai donc laissé ce terminal ouvert, puis j'ai ouvert dans le navigateur de Kali l'adresse `http://127.0.0.1:1024`.

![Page Apache affichée à travers le tunnel](images/ssh/ssh_13_apache_via_tunnel.png)

*Figure 16 — La page par défaut d'Apache (« It works! ») s'affiche via 127.0.0.1:1024.*

Le navigateur interroge une adresse locale de Kali, mais la page reçue est celle d'Apache sur `TPRx`. La requête HTTP a donc bien traversé le tunnel.

Dans mon cas, Apache écoutait aussi sur l'interface réseau du serveur : il était donc joignable directement par `http://192.168.1.25`. Le tunnel devient vraiment indispensable quand le service n'écoute qu'en local ou quand son port est filtré. C'est le cas de la base de données présentée ci-dessous.

#### 1.6.4 Test avec une base de données

La fiche demande aussi de tester le tunnel avec une base de données. J'ai utilisé MariaDB sur `TPRx`.

Le paquet était déjà présent sur le serveur :

```bash
sudo apt install mariadb-server -y
```

![MariaDB déjà installé sur TPRx](images/ssh/ssh_14_installation_mariadb.png)

*Figure 17 — mariadb-server est déjà installé sur TPRx (version 1:11.8.6-5ubuntu0.1).*

J'ai ensuite activé le service et vérifié son état :

```bash
sudo systemctl enable --now mariadb
sudo systemctl status mariadb --no-pager
```

`enable --now` combine les deux actions vues pour SSH : activation au démarrage et démarrage immédiat.

![Service MariaDB actif](images/ssh/ssh_15_mariadb_service.png)

*Figure 18 — Le service MariaDB 11.8.6 est actif et activé au démarrage.*

```bash
sudo ss -tlnp | grep 3306
```

![MariaDB en écoute locale uniquement](images/ssh/ssh_16_mariadb_port_local.png)

*Figure 19 — MariaDB (processus mariadbd) écoute uniquement sur 127.0.0.1:3306.*

Contrairement à SSH (`0.0.0.0:22`), MariaDB n'écoute que sur `127.0.0.1` : c'est la configuration par défaut sur Ubuntu. Le service n'est accessible que depuis le serveur lui-même.

J'ai ensuite créé une base, un utilisateur et une petite table de test, dans la console MariaDB ouverte avec `sudo mariadb` :

```sql
CREATE DATABASE tp_ssh;
CREATE USER 'tp_ssh'@'localhost' IDENTIFIED BY '********';
GRANT ALL PRIVILEGES ON tp_ssh.* TO 'tp_ssh'@'localhost';
FLUSH PRIVILEGES;
USE tp_ssh;
CREATE TABLE etudiants (id INT PRIMARY KEY, nom VARCHAR(50));
INSERT INTO etudiants VALUES (1, 'Moustapha FALL'), (2, 'Cheikh Mbacke DIENE');
SHOW GRANTS FOR 'tp_ssh'@'localhost';
```

![Création de la base, de l'utilisateur et de la table](images/ssh/ssh_17_mariadb_base_utilisateur.png)

*Figure 20 — Création de la base tp_ssh, du compte tp_ssh@localhost et de la table etudiants.*

Pour MariaDB, un compte est défini par un nom **et** un hôte : `tp_ssh@localhost` et `tp_ssh@127.0.0.1` sont deux comptes différents. Mon binôme, en faisant ce test dans son environnement, avait créé le compte pour `127.0.0.1` et sa connexion avait été refusée, car la connexion arrivant par le tunnel était identifiée comme venant de `localhost`. J'ai donc créé directement le compte pour `localhost`.

Avant d'ouvrir le tunnel, j'ai vérifié depuis Kali que la base n'était pas joignable directement :

```bash
mariadb -h 192.168.1.25 -P 3306 -u tp_ssh -p
```

![Échec de l'accès direct à MariaDB](images/ssh/ssh_18_acces_direct_refuse.png)

*Figure 21 — Erreur 2002 : le client n'arrive pas à joindre MariaDB sur 192.168.1.25.*

L'erreur `ERROR 2002 (HY000): Can't connect to server` confirme ce que montrait `ss` : le port 3306 n'est pas accessible depuis le réseau.

Sur Kali, j'ai ensuite ouvert un tunnel qui relie le port local `3307` au port `3306` du serveur :

```bash
ssh -L 3307:127.0.0.1:3306 moustapha@192.168.1.25
```

![Tunnel SSH vers MariaDB](images/ssh/ssh_19_tunnel_mariadb.png)

*Figure 22 — Session SSH ouverte avec la redirection du port local 3307 vers 127.0.0.1:3306 sur TPRx.*

J'ai choisi le port `3307` pour éviter un conflit avec un éventuel MariaDB local qui utiliserait déjà le `3306` sur Kali. Le terminal du tunnel restant ouvert, je me suis connecté à la base dans un second terminal :

```bash
mariadb -h 127.0.0.1 -P 3307 -u tp_ssh -p
```

![Connexion à MariaDB à travers le tunnel](images/ssh/ssh_20a_connexion_mariadb_tunnel.png)

*Figure 23 — Connexion acceptée : le client se connecte au serveur MariaDB 11.8.6 de TPRx via 127.0.0.1:3307.*

```sql
SHOW DATABASES;
USE tp_ssh;
SELECT * FROM etudiants;
```

![Lecture des données à travers le tunnel](images/ssh/ssh_20b_requetes_mariadb_tunnel.png)

*Figure 24 — La base tp_ssh et les deux lignes de la table etudiants sont lues depuis Kali.*

Le client se connecte à une adresse locale de Kali, mais il reçoit la version du serveur de `TPRx` et les données créées dessus. La connexion a été acceptée pour le compte `tp_ssh@localhost` : du point de vue de MariaDB, elle vient bien du serveur lui-même, puisque c'est `sshd` sur `TPRx` qui la transmet.

Ce test montre l'intérêt réel du tunnel : la base reste fermée au réseau (figure 21), mais un utilisateur qui a un accès SSH peut quand même l'utiliser de façon chiffrée.

### 1.7 Difficultés rencontrées

- **Test de la clé sans `-i`** : une connexion sans mot de passe ne prouve pas à elle seule quelle clé est utilisée, puisque le client essaie aussi ses clés par défaut. Le test avec `-i` et la comparaison des empreintes dans le journal du serveur ont levé le doute.
- **Maintien du tunnel** : le tunnel s'arrête dès que la session SSH qui le porte est fermée. Il faut garder ce terminal ouvert et faire les tests dans un autre terminal ou dans le navigateur.
- **Hôte du compte MariaDB** : un compte créé pour `127.0.0.1` ne correspond pas à une connexion identifiée comme `localhost`. Ce problème, rencontré par mon binôme, a été évité ici en créant directement le compte `tp_ssh@localhost`.

### 1.8 Conclusion

Ce TP m'a permis d'installer et de vérifier un serveur OpenSSH sur Ubuntu, de m'y connecter depuis Kali et de remplacer le mot de passe par une authentification par clé Ed25519. J'ai aussi observé un fonctionnement propre aux versions récentes d'Ubuntu : le port 22 est ouvert par systemd grâce à l'activation par socket.

La partie sur les tunnels montre que SSH ne sert pas seulement à ouvrir un terminal distant. Il permet aussi de transporter d'autres protocoles de façon chiffrée : HTTP vers Apache, puis MariaDB, qui n'était pourtant accessible qu'en local sur `TPRx`. Cette notion de tunnel sera réutilisée dans les TP VNC et noVNC pour sécuriser des connexions qui circulent en clair.

---

## 2. RDP — Remote Desktop Protocol

### 2.1 Présentation

**RDP** est le protocole de bureau à distance de Microsoft. Il permet d'ouvrir une session graphique complète sur un ordinateur Windows depuis un autre poste. Le serveur écoute par défaut sur le **port 3389**, en TCP et en UDP ; ce port peut être changé côté serveur et côté client.

Sous Windows, le serveur RDP n'est disponible que sur les éditions Professionnel, Entreprise et Éducation. Côté client, on peut utiliser l'outil Windows « Connexion Bureau à distance » (`mstsc`), l'application Windows App, ou Remmina sous Linux.

Depuis Windows Vista, RDP prend en charge la **NLA (Network Level Authentication)** et le chiffrement TLS. Avec la NLA, l'utilisateur s'authentifie avant même que la session distante soit créée.

### 2.2 Environnement

| Rôle | Machine | Adresse |
|---|---|---|
| Serveur RDP | DESKTOP-NU8PHI6 (Windows 11 Pro) | `192.168.43.70` |
| Client RDP | Kali avec Remmina | `192.168.43.141` |
| Serveur xrdp (sens inverse) | Kali | `192.168.43.141` |
| Client du sens inverse | DESKTOP-NU8PHI6 | `192.168.43.70` |

### 2.3 Configuration du serveur Windows (Partie 1)

#### 2.3.1 Vérification de l'édition

Dans Paramètres > Système > Informations système, nous avons vérifié l'édition de Windows. Le PC tourne sous **Windows 11 Professionnel, version 26H2** : il peut donc servir de serveur RDP.

![Version de Windows](images/rdp/rdp_01_version_windows.png)

*Figure 25 — Windows 11 Professionnel, version 26H2.*

#### 2.3.2 Activation du Bureau à distance

Dans Paramètres > Système > Bureau à distance, nous avons activé l'option. La page indique aussi le nom du PC, **DESKTOP-NU8PHI6**, que l'on peut utiliser à la place de l'adresse IP.

![Activation du Bureau à distance](images/rdp/rdp_02_bureau_distance.png)

*Figure 26 — Bureau à distance activé sur DESKTOP-NU8PHI6.*

#### 2.3.3 Utilisateurs autorisés

Par défaut, seuls les membres du groupe Administrateurs peuvent se connecter. Le compte `Cheikh_Mbacke` est administrateur ; il a donc déjà l'accès, et nous n'avons pas eu besoin d'ajouter d'autre utilisateur.

![Utilisateurs du Bureau à distance](images/rdp/rdp_03_utilisateurs.png)

*Figure 27 — Le compte Cheikh_Mbacke a déjà accès au Bureau à distance.*

#### 2.3.4 Pare-feu et service

La fiche demande de vérifier les règles « Bureau à distance » dans le pare-feu. Nous l'avons fait en PowerShell, en administrateur :

```powershell
Get-NetFirewallRule | Where-Object {$_.DisplayName -match "Bureau à distance|Remote Desktop"} | Format-Table Name, DisplayName, Enabled, Profile
Enable-NetFirewallRule -Name "RemoteDesktop-UserMode-In-TCP"
Enable-NetFirewallRule -Name "RemoteDesktop-UserMode-In-UDP"
Get-NetTCPConnection -LocalPort 3389 -State Listen
Get-Service TermService
```

- `Get-NetFirewallRule` liste les règles RDP, avec leur état (`Enabled`) et le profil réseau auquel elles s'appliquent (`Profile`) ;
- `Enable-NetFirewallRule` active les règles TCP et UDP entrantes ;
- `Get-NetTCPConnection` vérifie que le port 3389 est en écoute ;
- `Get-Service TermService` vérifie le service « Services Bureau à distance ».

![Pare-feu, port 3389 et service](images/rdp/rdp_04_parefeu_service.png)

*Figure 28 — Règles TCP et UDP actives sur tous les profils (Any), port 3389 en écoute, service TermService démarré.*

Les règles TCP et UDP sont actives avec le profil `Any`, c'est-à-dire pour les réseaux de domaine, privés et publics. Le port 3389 écoute sur `0.0.0.0` et `::`, et le service est en cours d'exécution (`Running`). Le serveur est prêt.

### 2.4 Premier essai sur un autre poste Windows

Avant d'utiliser le PC de Cheikh, nous avons fait un premier essai avec un autre PC Windows du groupe, sur un partage de connexion en `172.20.10.0/28` : serveur Windows en `172.20.10.4`, client Kali en `172.20.10.7`. Cet essai est présenté à part, car il ne concerne pas DESKTOP-NU8PHI6, mais le problème rencontré et sa résolution sont utiles.

![Profil RDP dans Remmina (premier essai)](images/rdp/rdp_05_essai_hp_remmina_profil.png)

*Figure 29 — Profil de connexion RDP vers 172.20.10.4 dans Remmina.*

**Problème constaté.** La connexion échouait avec le message « Échec de connexion au serveur RDP ».

![Échec de connexion Remmina (premier essai)](images/rdp/rdp_06_essai_hp_remmina_echec.png)

*Figure 30 — Message d'échec de Remmina, qui ne donne pas la cause.*

**Diagnostic.** Le message de Remmina ne donne pas la cause, nous avons donc testé le port depuis Kali :

```bash
nc -zv -w 5 172.20.10.4 3389
nc: connect to 172.20.10.4 port 3389 (tcp) timed out: Operation now in progress
```

`nc -zv` tente une connexion TCP sans envoyer de données (`-z`) et affiche le résultat (`-v`) ; `-w 5` limite l'attente à 5 secondes. Un **timeout** signifie que les paquets n'obtiennent aucune réponse : ils sont filtrés en chemin. Un refus (`refused`) aurait plutôt indiqué que rien n'écoutait sur le port.

Côté Windows, nous avons vérifié que le réseau fonctionnait (ping vers Kali) et que le port était bien en écoute (`netstat`) :

![Ping et netstat (premier essai)](images/rdp/rdp_07_essai_hp_ping_netstat.png)

*Figure 31 — Le ping vers Kali (172.20.10.7) répond et le port 3389 est en LISTENING.*

Le réseau et le service étaient donc corrects. Il ne restait que le **pare-feu Windows** : sur un partage de connexion, Windows classe souvent le réseau en profil **Public**, et la règle RDP de ce poste ne s'appliquait pas à ce profil.

**Solution.** Nous avons créé une règle valable pour tous les profils, dans un PowerShell ouvert en administrateur. La première tentative, faite sans les droits administrateur, a renvoyé « Accès refusé ».

```powershell
New-NetFirewallRule -DisplayName "RDP 3389" -Direction Inbound -Protocol TCP -LocalPort 3389 -Action Allow -Profile Any
```

**Résultat.** La règle a été créée (`Enabled : True`, `Profile : Any`) et le port est devenu accessible :

```bash
nc -zv -w 5 172.20.10.4 3389
Connection to 172.20.10.4 3389 port [tcp/ms-wbt-server] succeeded!
```

Cet essai montre l'intérêt de tester le port avant de chercher l'erreur dans le client. C'est aussi pour cela que, sur DESKTOP-NU8PHI6, nous avons vérifié dès le départ que les règles étaient actives pour le profil `Any` (section 2.3.4).

### 2.5 Connexion depuis Kali avec Remmina (Partie 3)

Sur Kali, Remmina et son greffon RDP s'installent avec :

```bash
sudo apt update
sudo apt install remmina remmina-plugin-rdp
```

Dans Remmina, on crée une nouvelle connexion avec le protocole **RDP**, l'adresse du serveur (`192.168.43.70`), puis le nom d'utilisateur et le mot de passe du compte Windows.

Point important pour l'authentification : sur un compte Windows protégé par un **code PIN Windows Hello**, le PIN ne sert qu'à ouvrir la session devant le PC. En RDP, il faut le **mot de passe du compte**. Pour un compte Microsoft, il s'agit de l'adresse e-mail et du mot de passe Microsoft.

![Profil RDP vers le PC de Cheikh](images/rdp/rdp_11_remmina_config.png)

*Figure 32 — Profil Remmina : protocole RDP, serveur 192.168.43.70, utilisateur cheikh_mbacke.*

![Bureau Windows dans Remmina](images/rdp/rdp_12_bureau_windows_remmina.png)

*Figure 33 — Bureau de DESKTOP-NU8PHI6 affiché dans Remmina sur Kali ; le terminal ouvert à distance confirme l'adresse 192.168.43.70.*

La connexion fonctionne : la fenêtre Remmina, sur Kali, affiche le bureau du PC de Cheikh. Pour le vérifier, nous avons lancé `ipconfig` dans la session distante : l'adresse affichée, `192.168.43.70`, est bien celle du serveur indiqué dans le profil. Les règles de pare-feu ayant été vérifiées dès le départ (section 2.3.4), nous n'avons pas rencontré ici le blocage du premier essai.

### 2.6 Connexion de Windows vers Kali avec xrdp (Partie 2)

Pour tester le client Windows, nous avons inversé les rôles : Kali devient serveur RDP et le PC de Cheikh se connecte avec `mstsc`. Kali n'ayant pas de serveur RDP par défaut, nous avons installé **xrdp** :

```bash
sudo apt update && sudo apt install -y xrdp
sudo systemctl enable --now xrdp
```

xrdp implémente le protocole RDP sous Linux. Il écoute sur le port 3389 et ouvre une session graphique pour l'utilisateur qui se connecte.

Depuis Windows, nous avons lancé « Connexion Bureau à distance » vers l'adresse de Kali, `192.168.43.141`. L'écran de connexion de xrdp s'affiche :

![Écran de connexion xrdp](images/rdp/rdp_08_xrdp_login.png)

*Figure 34 — Écran de connexion de xrdp, ouvert depuis Windows vers 192.168.43.141:3389.*

**Problème constaté.** La première tentative a échoué avec le message « User does not exist, or could not be authenticated ».

![Erreur d'authentification xrdp](images/rdp/rdp_09_xrdp_erreur_auth.png)

*Figure 35 — Refus d'authentification par xrdp.*

**Diagnostic et solution.** Le compte existait bien : c'est le mot de passe qui arrivait faux. L'écran de connexion de xrdp peut utiliser une disposition **QWERTY**, alors que nous tapions en AZERTY, ce qui inverse certaines lettres (a/q, z/w) et modifie les chiffres. Il faut taper le mot de passe en tenant compte de cette disposition, ou utiliser temporairement un mot de passe sans ces caractères.

Autre point à connaître : un utilisateur ne doit pas être connecté **en même temps** en local sur Kali et en RDP, sinon la session distante peut rester sur un écran noir. Il faut fermer la session locale avant de se connecter.

La capture du bureau Kali affiché dans le client Windows, après la connexion, n'a pas été conservée.

La fiche demande aussi d'explorer les options du client Windows (bouton « Afficher les options ») : **Affichage** pour la résolution et la profondeur de couleur, **Ressources locales** pour le son, le presse-papiers et les lecteurs, **Expérience** pour adapter la qualité au débit.

Nous avons utilisé ces options pendant le TP, sans en garder de capture.

### 2.7 Bureau à distance de VirtualBox (Partie 4)

VirtualBox intègre son propre serveur de bureau à distance, appelé **VRDE / VRDP**. VRDP est une extension compatible avec RDP : n'importe quel client RDP standard peut donc afficher la machine virtuelle. Ce serveur est fourni par l'**Extension Pack** de VirtualBox, et il est désactivé par défaut. Il ne dépend pas du système invité : c'est VirtualBox, sur la machine hôte, qui envoie l'écran de la VM.

Le test a été fait sur le PC de Cheikh, qui sert d'hôte VirtualBox. Dans les paramètres de la VM « Ubuntu », rubrique **Affichage > Bureau à distance**, nous avons activé le serveur :

![Configuration du Bureau à distance de VirtualBox](images/rdp/rdp_13_virtualbox_vrde.png)

*Figure 36 — Serveur activé sur le port 3390, méthode de sécurité TLS, authentification « Aucune ».*

- **Port 3390** : le port par défaut de VRDP est 3389, mais ce port est déjà utilisé par le Bureau à distance de Windows sur ce PC (section 2.3). Un seul serveur peut utiliser un port donné, nous avons donc pris 3390.
- **Security Method : TLS** : la connexion est chiffrée.
- **Authentication Method : Aucune** : aucun identifiant n'est demandé.

La fenêtre affichait aussi « Paramètre invalide détecté ». Nous n'avons pas relevé quel réglage était en cause ; cet avertissement n'a pas empêché la connexion.

Les adresses de l'hôte ont été relevées avec `ipconfig` :

![Adresses IP de l'hôte](images/rdp/rdp_14_ipconfig_hote.png)

*Figure 37 — Hôte : 192.168.56.101 sur le réseau privé VirtualBox et 192.168.43.70 en Wi-Fi.*

La connexion a été lancée depuis l'application Windows App vers `192.168.56.104:3390`, c'est-à-dire l'adresse de la VM Ubuntu sur le réseau privé hôte de VirtualBox. La fiche, elle, se connecte à l'adresse IP de la machine physique, puisque le serveur VRDP est porté par VirtualBox sur l'hôte. Le PC client étant lui-même l'hôte, l'adresse de la VM était joignable directement depuis Windows. Avant d'ouvrir la session, le client affiche un avertissement de certificat :

![Avertissement de certificat](images/rdp/rdp_15_certificat_vrde.png)

*Figure 38 — Certificat non vérifié : le nom (« Ubuntu ») ne correspond pas à l'adresse demandée, et le certificat n'émane pas d'une autorité de confiance.*

Cet avertissement est normal : le serveur utilise un **certificat auto-signé** au nom de la VM, et non un certificat délivré par une autorité reconnue. Dans un réseau de TP, on peut accepter ; en production, il faudrait un certificat de confiance pour éviter une attaque de l'homme du milieu.

![Bureau de la VM via RDP](images/rdp/rdp_16_bureau_vm_vrde.png)

*Figure 39 — Bureau Ubuntu de la VM affiché via RDP depuis Windows.*

Le bureau de la VM s'affiche. Comme l'authentification est réglée sur « Aucune », toute personne qui peut joindre ce port peut voir et contrôler la VM. C'est acceptable pour un test, mais il faudrait choisir une authentification (par exemple « External », qui s'appuie sur les comptes de l'hôte) dans un vrai déploiement.

### 2.8 Conclusion

Nous avons configuré un serveur RDP sur Windows 11 Pro, vérifié le pare-feu et le service, puis testé l'accès depuis Linux avec Remmina. Le premier essai sur un autre poste montre qu'un échec RDP vient souvent du pare-feu et du profil réseau, et qu'un simple test de port permet de le repérer vite. Le sens inverse avec xrdp montre que RDP n'est pas réservé à Windows, et la Partie 4 que VirtualBox peut afficher une VM à n'importe quel client RDP. RDP est chiffré par défaut, mais les avertissements de certificat et l'option d'authentification « Aucune » rappellent qu'il faut le configurer avec soin.

## 3. VNC — Virtual Network Computing

### 3.1 Présentation

**VNC** permet de voir et de contrôler l'écran d'une machine distante. Il repose sur le protocole **RFB (Remote Framebuffer)**. Comme il travaille au niveau de l'image de l'écran (le *framebuffer*), il fonctionne avec n'importe quel système de fenêtres. Quand plusieurs serveurs tournent sur une même machine, le serveur numéro N écoute en général sur le **port 5900 + N** : le display `:2` correspond donc au port **5902**.

Contrairement à RDP, VNC transmet l'écran sans gérer lui-même un chiffrement fort : une connexion directe circule en clair. C'est pourquoi la fiche ajoute un tunnel SSH.

### 3.2 Environnement

| Rôle | Machine | Adresse |
|---|---|---|
| Serveur VNC | VM `TPRx` (Ubuntu 26.04, accès par pont) | `192.168.43.122` |
| Client 1 | Kali avec Remmina | `192.168.43.141` |
| Client 2 | DESKTOP-NU8PHI6 avec RealVNC Viewer | `192.168.43.70` |

### 3.3 Installation du serveur (Partie 1)

#### 3.3.1 Choix de TigerVNC

La fiche propose TigerVNC, RealVNC ou x11vnc. Nous avons choisi **TigerVNC**, car toutes les commandes de la fiche (`vncserver :1`, `xstartup`) sont écrites pour lui. x11vnc partage l'écran déjà ouvert au lieu de créer une session séparée, et RealVNC Server est un logiciel propriétaire.

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install tigervnc-standalone-server -y
```

![Installation de TigerVNC](images/vnc/vnc_01_install.png)

*Figure 40 — Installation de TigerVNC 1.15.0 sur TPRx.*

La commande `vncserver -version` n'affichant rien sur cette version, nous avons vérifié l'installation avec `dpkg -l | grep tigervnc` : les trois paquets `tigervnc-common`, `tigervnc-standalone-server` et `tigervnc-tools` sont marqués `ii` (installés), en version 1.15.0.

#### 3.3.2 Environnement de bureau

Ubuntu utilise GNOME, qui fonctionne mal dans une session TigerVNC. Comme le propose la fiche, nous avons installé **XFCE**, plus léger :

```bash
sudo apt install xfce4 xfce4-goodies -y
```

#### 3.3.3 Initialisation : display `:2` au lieu de `:1`

La commande de la fiche, `vncserver :1`, a renvoyé : `A X11 server is already running for display :1`. Sur Ubuntu, l'écran de connexion utilise le display `:0` et la session GNOME ouverte prend le `:1`. Nous avons donc utilisé le display `:2` :

```bash
vncserver :2
New Xtigervnc server 'TPRx:2 (moustapha)' on port 5902 for display :2.
```

À la première exécution, la commande demande le **mot de passe VNC**. Seuls les 8 premiers caractères sont pris en compte. Nous avons répondu `n` à la question sur le mot de passe « lecture seule ».

Deux différences avec la fiche : le port devient **5902**, et la configuration n'est plus dans `~/.vnc/`, mais dans **`~/.config/tigervnc/`**, comme l'indique le chemin du fichier `passwd` dans la sortie.

#### 3.3.4 Le fichier xstartup

Le fichier `xstartup` indique quel environnement graphique lancer dans la session VNC. Nous avons d'abord utilisé celui de la fiche :

![xstartup de la fiche](images/vnc/vnc_02_xstartup_tp.png)

*Figure 41 — Fichier xstartup tel que proposé par la fiche.*

Il a fallu le corriger en plusieurs étapes.

**Problème 1 : la session s'arrête tout de suite.**

![Session arrêtée en moins de 3 secondes](images/vnc/vnc_03_exited_early.png)

*Figure 42 — « Session startup ... cleanly exited too early (< 3 seconds) ».*

- *Diagnostic* : `startxfce4 &` lance XFCE en arrière-plan, donc le script se termine aussitôt. Les versions récentes de TigerVNC ferment la session dès que `xstartup` se termine. L'erreur sur `~/.Xresources` (fichier absent) n'est pas bloquante.
- *Solution* : lancer XFCE au premier plan avec `exec`, sans `&`, pour que le script reste actif tant que XFCE tourne.

**Problème 2 : `dbus-launch` introuvable.** Pour isoler la session XFCE, nous l'avons lancée avec `dbus-launch`, qui crée un bus de messages propre à la session. Le log a alors indiqué que la commande n'existait pas.

![dbus-launch introuvable](images/vnc/vnc_04_dbus_absent.png)

*Figure 43 — « exec: dbus-launch : non trouvé » ; on voit aussi l'IP de TPRx, 192.168.43.122.*

- *Solution* : installer le paquet qui la fournit.

```bash
sudo apt install dbus-x11 -y
```

**Problème 3 : conflit avec la session GNOME (Wayland).** La session GNOME de la VM tourne sous **Wayland**. En lançant `vncserver` depuis un terminal GNOME, XFCE héritait de la variable `WAYLAND_DISPLAY`. Certains de ses composants, comme le démon de notification, essayaient alors de s'afficher sur l'écran GNOME au lieu de la session VNC.

![Conflit Wayland](images/vnc/vnc_05_wayland_popup.png)

*Figure 44 — Le démon de notification XFCE apparaît dans GNOME ; en bas, le serveur écoute bien sur 0.0.0.0:5902.*

- *Solution* : retirer les variables héritées de GNOME et forcer XFCE à utiliser X11.

Fichier `~/.config/tigervnc/xstartup` final :

```bash
#!/bin/bash
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=x11
export GDK_BACKEND=x11
exec dbus-launch --exit-with-session startxfce4
```

- `unset SESSION_MANAGER` et `unset DBUS_SESSION_BUS_ADDRESS` détachent la session de celle de GNOME ;
- `unset WAYLAND_DISPLAY`, `XDG_SESSION_TYPE=x11` et `GDK_BACKEND=x11` obligent les applications à s'afficher sur le serveur X de VNC ;
- `exec dbus-launch --exit-with-session startxfce4` lance XFCE au premier plan avec son propre bus, qui s'arrête avec la session.

```bash
chmod +x ~/.config/tigervnc/xstartup
vncserver -kill :2
vncserver :2 -localhost no
```

Par défaut, TigerVNC n'écoute que sur `127.0.0.1`. L'option `-localhost no` le fait écouter sur toutes les interfaces, ce qui est nécessaire pour la connexion directe de la Partie 2. La commande `ss -tlnp | grep 5902` affiche alors `0.0.0.0:5902` (visible en bas de la figure précédente).

### 3.4 Connexion depuis les clients (Partie 2)

**Depuis Kali avec Remmina.** Il faut choisir le greffon « VNC pour Remmina », et non le mode écoute, qui sert au cas où le serveur se connecte au client. L'adresse doit contenir le port : `192.168.43.122:5902`. Sans port, Remmina essaie le 5900 et la connexion échoue.

![Greffon VNC dans Remmina](images/vnc/vnc_06_remmina_plugin.png)

*Figure 45 — Choix du greffon VNC dans Remmina.*

![Bureau XFCE dans Remmina](images/vnc/vnc_07_remmina_xfce.png)

*Figure 46 — Bureau XFCE de TPRx affiché dans Remmina depuis Kali.*

**Depuis Windows avec RealVNC Viewer.** Sur le PC de Cheikh, nous avons utilisé la connexion directe vers `192.168.43.122:5902` :

![Adresse dans RealVNC](images/vnc/vnc_08_realvnc_adresse.png)

*Figure 47 — Connexion directe à 192.168.43.122:5902 dans RealVNC Viewer.*

![Avertissement de RealVNC](images/vnc/vnc_09_realvnc_avert.png)

*Figure 48 — RealVNC prévient que la connexion ne sera pas chiffrée.*

Cet avertissement est le point clé du TP : en connexion directe, tout circule en clair, y compris le mot de passe et les frappes clavier.

![Mot de passe VNC](images/vnc/vnc_10_realvnc_mdp.png)

*Figure 49 — Saisie du mot de passe VNC défini à l'initialisation.*

![Bureau XFCE dans RealVNC](images/vnc/vnc_11_realvnc_bureau.png)

*Figure 50 — Bureau XFCE de TPRx dans RealVNC, avec le gestionnaire de fichiers ouvert.*

![Ouverture d'un PDF à distance](images/vnc/vnc_12_realvnc_pdf.png)

*Figure 51 — Test des interactions : ouverture d'un document PDF sur la VM.*

### 3.5 Sécurisation avec un tunnel SSH (Partie 3)

Le principe est celui vu au chapitre 1 : on fait passer le trafic VNC dans une connexion SSH chiffrée. Sur `TPRx`, nous avons relancé VNC **sans** `-localhost no`, pour qu'il n'écoute plus qu'en local. Le serveur SSH étant déjà installé, seul ce changement était nécessaire.

```bash
vncserver -kill :2
vncserver :2
```

![Serveur VNC relancé](images/vnc/vnc_13_vncserver_local.png)

*Figure 52 — Serveur VNC relancé sur le display :2, en écoute locale.*

Depuis le PC de Cheikh, dans PowerShell, le client OpenSSH de Windows ouvre le tunnel :

```powershell
ssh -L 5902:localhost:5902 moustapha@192.168.43.122
```

![Tunnel SSH depuis Windows](images/vnc/vnc_14_tunnel_ssh.png)

*Figure 53 — Tunnel établi : l'empreinte de TPRx est acceptée, puis la session s'ouvre.*

Le port 5902 du PC Windows est relié, à travers SSH, au port 5902 de `TPRx`. Dans RealVNC, on se connecte alors à `localhost:5902` :

![Connexion à localhost:5902](images/vnc/vnc_15_realvnc_localhost.png)

*Figure 54 — RealVNC pointe vers localhost:5902.*

![Authentification via le tunnel](images/vnc/vnc_16_realvnc_localhost_mdp.png)

*Figure 55 — Authentification VNC à travers le tunnel.*

RealVNC affiche encore « non chiffrée », car il ne voit que la liaison vers `localhost`, à l'intérieur du même PC. Sur le réseau, en revanche, seul le flux SSH chiffré vers le port 22 circule.

**Différence entre les deux modes :**

| | Connexion directe | Tunnel SSH |
|---|---|---|
| Écoute du serveur VNC | `0.0.0.0:5902` | `127.0.0.1:5902` |
| Adresse dans le client | `192.168.43.122:5902` | `localhost:5902` |
| Trafic sur le réseau | RFB en clair, port 5902 | SSH chiffré, port 22 |
| Authentification | Mot de passe VNC seul | Compte SSH, puis mot de passe VNC |

**Vérification du chiffrement.** La fiche demande de vérifier que le trafic passe bien par SSH.

Le journal SSH de `TPRx` le confirme :

```bash
sudo journalctl -u ssh --since "2026-11-26" | grep Accepted
```

![Journal SSH pendant le TP VNC](images/vnc/vnc_17_journal_ssh.png)

*Figure 56 — Le 26 novembre à 16:30:02, connexion SSH acceptée pour moustapha depuis 192.168.43.70, le PC de Cheikh.*

La ligne `nov 26 16:30:02 ... Accepted password for moustapha from 192.168.43.70` correspond exactement à l'ouverture du tunnel depuis le PC de Cheikh (figure du tunnel, prise à 16:30). La méthode est `password`, car le PC de Cheikh n'avait pas de clé installée sur `TPRx`. Les connexions `publickey` depuis `192.168.43.141` sont celles de Kali.

Les tests `nc` et `ss` qui auraient confirmé l'écoute en `127.0.0.1:5902` pendant la session tunnelée n'ont pas été capturés, et nous n'avons pas fait d'analyse Wireshark. Avec Wireshark, on verrait uniquement du trafic SSH sur le port 22, et aucun échange sur le port 5902.

### 3.6 Conclusion

TigerVNC nous a permis de créer une session graphique distante indépendante de la session locale. Les difficultés venaient surtout de l'écart entre la fiche et les versions récentes : display `:1` déjà occupé, configuration déplacée, `xstartup` à réécrire pour le comportement de TigerVNC 1.15 et pour la session Wayland. Le TP montre surtout la limite de VNC : en connexion directe, tout passe en clair. Le tunnel SSH règle ce problème sans rien changer côté client, à part l'adresse.

## 4. noVNC

### 4.1 Présentation

**noVNC** est un client VNC écrit en HTML et JavaScript : il s'utilise dans un simple navigateur web, sans rien installer côté client.

Un navigateur ne peut pas ouvrir une connexion TCP brute vers un serveur VNC : il ne parle que HTTP et WebSocket. noVNC a donc besoin de **websockify**, une passerelle entre WebSocket et TCP. Websockify reçoit la connexion WebSocket du navigateur et la convertit en trafic TCP vers le serveur VNC, dans les deux sens. Il peut aussi servir lui-même les pages web de noVNC.

```
navigateur ──HTTP/WebSocket, port 6080──> websockify + noVNC (TPRx) ──TCP/RFB, port 5902──> TigerVNC (TPRx)
```

- **port 6080** : port web exposé par websockify, celui que l'on tape dans le navigateur ;
- **port 5902** : port du serveur TigerVNC (display `:2`), utilisé uniquement en interne sur `TPRx`.

### 4.2 Installation

Sur `TPRx`, TigerVNC et XFCE étaient déjà configurés (chapitre 3).

```bash
sudo apt install git -y
cd /opt && sudo git clone https://github.com/novnc/noVNC.git
```

La fiche installe websockify avec `sudo pip3 install websockify`. Sur Ubuntu récent, `pip` refuse d'installer des paquets dans le Python du système (environnement « externally managed »). Nous avons utilisé le paquet de la distribution :

```bash
sudo apt install websockify -y
```

### 4.3 Lancement du proxy

Le serveur VNC tourne sur le display `:2`. Il peut rester en écoute locale, car websockify est sur la même machine.

```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5902
```

![Lancement de novnc_proxy](images/novnc/novnc_01_proxy.png)

*Figure 57 — websockify écoute sur le port 6080 et relaie vers localhost:5902.*

La sortie confirme le fonctionnement :

- `Using installed websockify at /usr/bin/websockify` : le script utilise le paquet installé par apt ;
- `Listen on :6080` et `proxying from :6080 to localhost:5902` : le relais est en place ;
- `could not find self.pem` et `No SSL/TLS support` : aucun certificat n'est configuré, la page est donc servie en **HTTP non chiffré**.

La capture montre aussi que le dépôt existait déjà dans `/opt` (`le chemin de destination 'noVNC' existe déjà`) et que websockify était déjà installé : ces commandes avaient été lancées une première fois.

### 4.4 Accès depuis le navigateur

Depuis le PC de Cheikh, nous avons ouvert `http://192.168.43.122:6080/vnc.html` :

![Page d'accueil de noVNC](images/novnc/novnc_02_page.png)

*Figure 58 — Page d'accueil de noVNC, marquée « Non sécurisé » par le navigateur.*

![Mot de passe dans noVNC](images/novnc/novnc_03_mdp.png)

*Figure 59 — noVNC demande le mot de passe VNC.*

![Bureau dans le navigateur](images/novnc/novnc_04_bureau.png)

*Figure 60 — Bureau XFCE de TPRx affiché dans le navigateur.*

Le navigateur signale « Non sécurisé » : la page et le flux WebSocket circulent en HTTP simple, donc en clair, comme une connexion VNC directe.

### 4.5 Sécurisation avec un tunnel SSH

Sur le PC client, on relie le port local 6080 au port 6080 de `TPRx` :

```powershell
ssh -L 6080:localhost:6080 moustapha@192.168.43.122
```

Puis on ouvre `http://localhost:6080/vnc.html` :

![noVNC via le tunnel](images/novnc/novnc_05_tunnel.png)

*Figure 61 — Page noVNC ouverte via le tunnel, à l'adresse localhost:6080.*

L'adresse est en HTTP, mais le flux est transporté par SSH entre les deux machines : sur le réseau, il est chiffré. Pour que ce soit vraiment utile, il faudrait aussi lancer websockify en écoute locale uniquement ; sinon, le port 6080 reste joignable directement.

Nous avons refait le test plus tard depuis Kali, sur le réseau `192.168.1.0/24` où `TPRx` a l'adresse `192.168.1.25` :

```bash
ssh -L 6080:localhost:6080 moustapha@192.168.1.25
```

![Tunnel 6080 depuis Kali](images/novnc/novnc_06_tunnel_kali.png)

*Figure 62 — Tunnel SSH ouvert depuis Kali vers TPRx, avec redirection du port 6080.*

![noVNC via le tunnel depuis Kali](images/novnc/novnc_07_page_tunnel_kali.png)

*Figure 63 — Page noVNC chargée sur Kali à l'adresse http://localhost:6080/vnc.html.*

Dans les deux cas, la page noVNC est servie à travers le tunnel : le navigateur interroge `localhost`, et c'est `TPRx` qui répond. La connexion au bureau via le tunnel n'a pas été capturée ; elle passe par le même chemin que la page.

### 4.6 Tests et stabilité

Après un redémarrage de `TPRx`, ni le serveur VNC ni noVNC ne repartent automatiquement, car ils ont été lancés à la main dans un terminal. Pour un démarrage automatique, il faudrait créer deux services systemd : un pour `vncserver :2`, un pour `novnc_proxy`.

### 4.7 Questions de réflexion

**Quelle est l'utilité de websockify dans l'architecture de noVNC ?**
Websockify fait le pont entre le navigateur et le serveur VNC. Le navigateur ne sait ouvrir que des connexions HTTP et WebSocket, tandis que le serveur VNC attend une connexion TCP utilisant le protocole RFB. Websockify accepte la connexion WebSocket, puis transmet les données en TCP vers le serveur VNC, et inversement. Il sert aussi les fichiers de noVNC sur le port 6080.

**Quelles sont les différences entre noVNC et les clients VNC standards ?**

| Critère | noVNC | Client natif (RealVNC, Remmina) |
|---|---|---|
| Installation côté client | Aucune, un navigateur suffit | Logiciel à installer |
| Chemin de connexion | Navigateur → WebSocket → websockify → serveur VNC | Directement vers le serveur VNC |
| Port utilisé par le client | 6080 | 5902 |
| Composant en plus côté serveur | websockify | Aucun |

**Avantages et inconvénients de noVNC par rapport à une application native ?**
- *Avantages* : rien à installer, utilisable depuis n'importe quel appareil avec un navigateur, facile à intégrer dans une page web, un seul port web à ouvrir.
- *Inconvénients* : un service de plus à maintenir et à sécuriser, des performances en général moins bonnes, moins de fonctions qu'un client natif, et un trafic en clair tant qu'on n'ajoute pas de certificat TLS ou de tunnel.

### 4.8 Conclusion

noVNC rend une session VNC accessible depuis un navigateur. Le point essentiel est le rôle de websockify, qui traduit le WebSocket du navigateur en TCP pour le serveur VNC. Comme VNC, noVNC ne chiffre rien par défaut dans notre configuration, et le tunnel SSH reste la solution la plus simple pour protéger l'accès.

## 5. DHCP — Dynamic Host Configuration Protocol

### 5.1 Présentation

**DHCP** permet à un serveur de distribuer automatiquement aux clients une adresse IP et les autres paramètres réseau : masque, passerelle, serveurs DNS. On évite ainsi de configurer chaque machine à la main, et on limite les conflits d'adresses. Le protocole est défini par la **RFC 2131**.

L'attribution d'une adresse se fait en quatre messages, résumés par **DORA** :

1. **DHCPDISCOVER** : le client, qui n'a pas encore d'adresse, diffuse une demande sur son réseau local (source `0.0.0.0`, destination `255.255.255.255`) ;
2. **DHCPOFFER** : le serveur propose une adresse disponible, avec les paramètres associés ;
3. **DHCPREQUEST** : le client demande explicitement l'adresse proposée ;
4. **DHCPACK** : le serveur confirme l'attribution.

L'adresse est attribuée pour une durée limitée, le **bail**. Le client essaie de le renouveler à la moitié de cette durée (T1), puis à 87,5 % (T2). Le serveur écoute sur le port **UDP 67** et le client sur le port **UDP 68**. Les demandes étant envoyées en broadcast, elles ne traversent pas les routeurs : il faut un serveur, ou un agent relais, sur chaque réseau.

Pour le serveur, nous avons utilisé **Kea**, le serveur DHCP de l'ISC. Sur Ubuntu 26.04, l'ancien paquet `isc-dhcp-server` n'est plus disponible : la tentative d'installation faite en classe a échoué (« Impossible de trouver le paquet »), alors que `kea-dhcp4-server` s'est installé normalement, en version 3.0.3.

### 5.2 Consigne

La consigne donnée en classe comporte trois questions :

1. créer 3 machines sur un même réseau (réseau privé hôte ou réseau interne) ;
2. configurer le serveur DHCP pour qu'il fournisse les éléments TCP/IP aux 2 autres machines : réseau, masque, passerelle, plage d'adresses, bail et DNS ;
3. configurer une base de données qui stocke l'adresse IP, l'adresse MAC et le bail de chaque client.

L'enseignant a précisé que des machines virtuelles hébergées sur des PC différents pouvaient être reliées en accès par pont.

### 5.3 Architecture : un réseau commun à distance avec ZeroTier

Nous étions à distance pendant ce TP : la VM serveur était sur le PC de Moustapha, les deux VM clientes sur celui de Cheikh. Il fallait donc relier les trois machines comme si elles étaient sur le même réseau local.

Nous avons d'abord pensé à Tailscale, déjà utilisé pendant le TP RDP. Mais Tailscale fonctionne au niveau 3 (IP routée) et ne transporte pas le broadcast. Or le DHCPDISCOVER est justement un broadcast envoyé par une machine qui n'a pas encore d'adresse : il n'aurait jamais atteint le serveur. Nous avons donc utilisé **ZeroTier**, qui émule un vrai réseau Ethernet de niveau 2, broadcast compris. C'est l'équivalent d'un réseau interne VirtualBox, étendu à travers Internet.

Le réseau ZeroTier a été créé sur la console web, avec deux réglages importants :

![Réseau ZeroTier](images/dhcp/dhcp_00a_zerotier_reseau.png)

*Figure 64 — Réseau ZeroTier du binôme (identifiant 3b19b3a7166b685e).*

![Attribution automatique désactivée](images/dhcp/dhcp_00b_zerotier_autoassign_off.png)

*Figure 65 — Attribution automatique des adresses IPv4 désactivée.*

![Broadcast activé](images/dhcp/dhcp_00c_zerotier_broadcast.png)

*Figure 66 — Broadcast activé.*

- **attribution automatique d'adresses désactivée** : sinon, ZeroTier donnerait lui-même une adresse à chaque machine, et le serveur DHCP ne servirait à rien ;
- **broadcast activé** : il est indispensable pour que le DHCPDISCOVER circule.

Sur chacune des trois VM, ZeroTier a été installé puis relié au réseau :

```bash
curl -s https://install.zerotier.com | sudo bash
sudo zerotier-cli join 3b19b3a7166b685e
```

Chaque machine doit ensuite être autorisée sur la console :

![Membres du réseau](images/dhcp/dhcp_01_zerotier_membres.png)

*Figure 67 — Les trois VM autorisées, sans adresse ZeroTier.*

| Machine | Rôle | Interface DHCP | Adresse |
|---|---|---|---|
| `TPRx` (PC de Moustapha) | Serveur Kea + MariaDB | `zttqh5rt2i` | `10.10.10.1` (fixe) |
| `Lenovo` (PC de Cheikh, Ubuntu Desktop) | Client 1 | `zttqh5rt2i` | Attribuée par DHCP |
| `ubuntu-server` (PC de Cheikh) | Client 2 | `zttqh5rt2i` | Attribuée par DHCP |

Chaque VM garde sa carte habituelle pour l'accès à Internet (`enp0s3`), qui sert aussi à transporter ZeroTier. L'interface ZeroTier `zttqh5rt2i` joue le rôle du réseau interne du TP. Elle porte le même nom sur les trois machines, puisque ce nom est calculé à partir de l'identifiant du réseau.

![Interface ZeroTier sur le serveur](images/dhcp/dhcp_02a_interface_zt_serveur.png)

*Figure 68 — TPRx : interface zttqh5rt2i active, sans adresse IPv4.*

![Interface ZeroTier sur le client 1](images/dhcp/dhcp_02b_interface_zt_client_graphique.png)

*Figure 69 — Lenovo : réseau rejoint (statut OK, PRIVATE) et interface zttqh5rt2i.*

![Interface ZeroTier sur le client 2](images/dhcp/dhcp_02c_interface_zt_client_server.png)

*Figure 70 — ubuntu-server : interface zttqh5rt2i, sans adresse IPv4.*

L'état `UNKNOWN` est normal pour une interface virtuelle de ce type.

### 5.4 Configuration du serveur

#### 5.4.1 Adresse fixe

Le serveur DHCP doit avoir une adresse fixe sur le réseau qu'il dessert :

```bash
sudo ip addr add 10.10.10.1/24 dev zttqh5rt2i
```

![Adresse fixe du serveur](images/dhcp/dhcp_03_ip_fixe_serveur.png)

*Figure 71 — TPRx a l'adresse 10.10.10.1/24 sur zttqh5rt2i.*

#### 5.4.2 Base de données (question 3)

Kea peut enregistrer ses baux dans un simple fichier texte, ou dans une base MySQL/MariaDB. Depuis la version 3.0, le support MySQL est fourni par une bibliothèque séparée, que nous avons d'abord vérifiée :

```bash
ls /usr/lib/x86_64-linux-gnu/kea/hooks/ | grep -i mysql
```

![Bibliothèque MySQL de Kea](images/dhcp/dhcp_04_hook_mysql.png)

*Figure 72 — La bibliothèque libdhcp_mysql.so est présente.*

Nous avons ensuite préparé la base dans MariaDB :

```sql
CREATE DATABASE kea;
CREATE USER 'kea'@'localhost' IDENTIFIED BY '********';
GRANT ALL PRIVILEGES ON kea.* TO 'kea'@'localhost';
SET GLOBAL log_bin_trust_function_creators = 1;
FLUSH PRIVILEGES;
```

Le paramètre `log_bin_trust_function_creators` (noté au tableau en classe) autorise la création des fonctions et des déclencheurs nécessaires à Kea. Les tables sont créées par l'outil fourni avec Kea :

```bash
sudo kea-admin db-init mysql -u kea -p '********' -n kea
```

Kea enregistre les baux IPv4 dans la table **`lease4`**, qui contient notamment l'adresse IP, l'adresse MAC (`hwaddr`), la durée du bail (`valid_lifetime`), sa date d'expiration et le nom de la machine.

#### 5.4.3 Configuration de Kea (question 2)

Le fichier `/etc/kea/kea-dhcp4.conf` (format JSON) contient la version finale suivante, mot de passe masqué :

```json
{
  "Dhcp4": {
    "interfaces-config": { "interfaces": [ "zttqh5rt2i" ] },
    "hooks-libraries": [
      { "library": "/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_mysql.so" }
    ],
    "lease-database": {
      "type": "mysql", "name": "kea", "user": "kea",
      "password": "********", "host": "127.0.0.1", "port": 3306
    },
    "valid-lifetime": 3600,
    "renew-timer": 900,
    "rebind-timer": 1800,
    "subnet4": [
      {
        "id": 1,
        "subnet": "10.10.10.0/24",
        "pools": [ { "pool": "10.10.10.100 - 10.10.10.200" } ],
        "option-data": [
          { "name": "routers", "data": "10.10.10.1" },
          { "name": "domain-name-servers", "data": "8.8.8.8, 1.1.1.1" },
          { "name": "tftp-server-name", "data": "10.10.10.1" }
        ]
      }
    ]
  }
}
```

| Élément demandé | Paramètre Kea | Valeur |
|---|---|---|
| Interface servie | `interfaces-config` | `zttqh5rt2i` |
| Réseau et masque | `subnet` | `10.10.10.0/24` (masque `255.255.255.0`) |
| Plage | `pools` | `10.10.10.100` à `10.10.10.200` |
| Passerelle | option `routers` | `10.10.10.1` |
| DNS | option `domain-name-servers` | `8.8.8.8`, `1.1.1.1` |
| Bail | `valid-lifetime` | 3600 s |
| Renouvellement (T1, T2) | `renew-timer`, `rebind-timer` | 900 s, 1800 s |
| Stockage des baux | `lease-database` | MariaDB, base `kea` |

L'option `tftp-server-name` a été ajoutée pour illustrer les options complémentaires citées en classe (TFTP, FTP). Aucun serveur TFTP n'a été installé.

### 5.5 Problèmes rencontrés

**1. Accès refusé à la base.** `kea-admin db-init` a renvoyé `Access denied for user 'kea'@'localhost'`, alors que les tables Kea existaient déjà.

![Accès refusé pendant db-init](images/dhcp/dhcp_05a_echec_db_init.png)

*Figure 73 — kea-admin refuse la connexion, mais les tables Kea sont déjà présentes.*

- *Diagnostic* : la base et l'utilisateur `kea` avaient déjà été créés en classe avec un autre mot de passe. Notre `CREATE USER` n'a donc rien changé.
- *Difficulté supplémentaire* : la commande `sudo mariadb -e "ALTER USER ... 'KeaTP2026!' ..."` a échoué avec `bash: !': event not found`. Entre guillemets doubles, bash interprète le `!` comme un rappel de l'historique.
- *Solution* : redéfinir le mot de passe directement dans la console MariaDB, avec `ALTER USER 'kea'@'localhost' IDENTIFIED BY '...';`.

**2. Kea s'arrête au démarrage.** Le service passait à l'état `failed`.

![Échec du démarrage de Kea](images/dhcp/dhcp_07a_echec_service.png)

*Figure 74 — Le service s'arrête juste après avoir chargé la bibliothèque MySQL.*

Le journal complet (`journalctl -u kea-dhcp4-server -l`) donnait la cause :

```
DHCP4_CONFIG_LOAD_FAIL ... Unable to open database: Can't connect to local MySQL
server through socket '/var/run/mysqld/mysqld.sock' (13)
```

- *Diagnostic* : avec `"host": "localhost"`, le client MySQL passe par le fichier socket de MariaDB. Le code 13 signifie « permission refusée » : le service Kea n'a pas accès à ce fichier.
- *Solution* : se connecter en TCP, avec `"host": "127.0.0.1", "port": 3306`. MariaDB écoute sur cette adresse, comme on l'a vu au TP SSH.

Pendant cette panne, nous avons observé un comportement intéressant. Les DHCPDISCOVER des clients arrivaient bien sur le serveur, ce qui prouve que le broadcast traversait ZeroTier, mais personne n'y répondait :

![DISCOVER sans réponse](images/dhcp/dhcp_09a_discover_sans_reponse.png)

*Figure 75 — tcpdump sur TPRx : DHCPDISCOVER diffusés par Lenovo (MAC 5e:b0:c2:65:42:1d), sans réponse.*

Sans réponse, le client finit par s'attribuer une adresse **IPv4LL** (lien local, `169.254.0.0/16`). Cette adresse lui permet de communiquer uniquement sur le lien local.

![Adresse de secours](images/dhcp/dhcp_10a_client_ipv4ll.png)

*Figure 76 — Sans serveur DHCP, Lenovo prend l'adresse de secours 169.254.133.17.*

Après correction, Kea démarre correctement. Extrait de la sortie :

```
mariadb -h 127.0.0.1 -u kea -p'********' kea -e "SELECT COUNT(*) FROM lease4;"
| COUNT(*) |
|        0 |
sudo kea-admin db-version mysql -u kea -p '********' -n kea -h 127.0.0.1
30.0

Active: active (running) since Thu 2026-12-03 21:57:01 UTC
MYSQL_LB_DB opening MySQL lease database: host=127.0.0.1 name=kea password=***** port=3306 type=mysql universe=4 user=kea
DHCP4_STARTED Kea DHCPv4 server version 3.0.3 started

sudo ss -ulnp | grep ':67'
UNCONN 0 0 10.10.10.1:67 0.0.0.0:* users:(("kea-dhcp4",pid=16401,fd=11))
```

Kea est connecté à la base (schéma en version 30.0) et écoute sur `10.10.10.1:67`.

### 5.6 Résultats

#### 5.6.1 Côté clients

Sur chaque client, la demande d'adresse se fait avec `dhcpcd` sur l'interface ZeroTier :

```bash
sudo ip addr flush dev zttqh5rt2i
sudo dhcpcd -4 zttqh5rt2i
```

La première commande retire l'adresse de secours `169.254`.

![Client 2 configuré](images/dhcp/dhcp_11_client_server.png)

*Figure 77 — ubuntu-server a reçu l'adresse 10.10.10.101/24.*

#### 5.6.2 Échange observé sur le serveur

Pendant les demandes, `tcpdump` tournait sur TPRx :

```bash
sudo tcpdump -i zttqh5rt2i -n -v port 67 or port 68
```

Extrait pour le client Lenovo (la sortie complète est dans `annexes/dhcp_tcpdump_request_ack.txt`) :

```
22:00:48.032315 0.0.0.0.68 > 255.255.255.255.67: BOOTP/DHCP, Request from 5e:b0:c2:65:42:1d
            DHCP-Message (53), length 1: Request
            Requested-IP (50), length 4: 10.10.10.100
            Hostname (12), length 6: "Lenovo"
22:00:48.036212 10.10.10.1.67 > 10.10.10.100.68: BOOTP/DHCP, Reply
          Your-IP 10.10.10.100
            DHCP-Message (53), length 1: ACK
            Subnet-Mask (1), length 4: 255.255.255.0
            Default-Gateway (3), length 4: 10.10.10.1
            Domain-Name-Server (6), length 8: 8.8.8.8,1.1.1.1
            Lease-Time (51), length 4: 3391
            Server-ID (54), length 4: 10.10.10.1
            RN (58), length 4: 900
            RB (59), length 4: 1800
```

Le DHCPACK contient exactement les éléments configurés : adresse `10.10.10.100`, masque, passerelle, DNS, et les temps de renouvellement T1 = 900 s et T2 = 1800 s. La durée restante du bail (3391 s au lieu de 3600 s) montre que ce bail existait déjà : Lenovo l'avait obtenu quelques minutes plus tôt, juste après le redémarrage de Kea. Il redemande donc directement son adresse avec un **REQUEST** (champ `Requested-IP`), sans repasser par DISCOVER et OFFER. L'échange est le même pour ubuntu-server, avec l'adresse `10.10.10.101`.

Les quatre étapes de DORA apparaissent donc dans nos traces, mais pas toutes dans la même capture : le **DISCOVER** à la figure du DISCOVER sans réponse (broadcast de `0.0.0.0` vers `255.255.255.255`), puis le **REQUEST** et l'**ACK** ci-dessus. L'**OFFER** a eu lieu à 21:57, au moment de la première attribution, pendant que la capture n'était pas active.

#### 5.6.3 Base de données (question 3)

```bash
sudo mariadb kea -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, valid_lifetime AS bail_s, expire, hostname FROM lease4;"
```

![Baux enregistrés dans MariaDB](images/dhcp/dhcp_12_baux_mariadb.png)

*Figure 78 — Les deux baux enregistrés dans la table lease4.*

Kea stocke l'adresse IP sous forme d'entier (`INET_NTOA` la convertit en notation pointée) et l'adresse MAC en binaire (`HEX` l'affiche). Les adresses MAC `5EB0C265421D` et `5E16FF4A9122` sont bien celles des interfaces ZeroTier de Lenovo et d'ubuntu-server, visibles dans les captures `tcpdump` et `ip link`. Le bail de 3600 secondes et sa date d'expiration correspondent à la configuration.

### 5.7 Réponses aux questions

1. **Trois machines sur un même réseau** : le serveur TPRx et les deux clients ont été reliés par un réseau ZeroTier de niveau 2. Il joue le rôle du réseau interne demandé, alors que les machines étaient sur deux PC distants.
2. **Distribution des éléments TCP/IP** : Kea attribue aux clients une adresse de la plage `10.10.10.100` à `.200`, le masque `255.255.255.0`, la passerelle `10.10.10.1`, les DNS `8.8.8.8` et `1.1.1.1`, et un bail de 3600 s. On le voit dans le DHCPACK et sur les clients (`10.10.10.100` et `10.10.10.101`).
3. **Stockage dans une base de données** : les baux sont enregistrés dans MariaDB (table `lease4`), avec l'adresse IP, l'adresse MAC, la durée et l'expiration du bail, et le nom du client.

### 5.8 Conclusion

Ce TP nous a permis de mettre en place un serveur DHCP moderne (Kea) avec stockage des baux dans une base de données, et d'observer le protocole sur le réseau. La principale difficulté était de travailler à distance : il fallait un réseau capable de transporter le broadcast, ce qui nous a fait choisir ZeroTier plutôt que Tailscale. La panne de Kea a même été utile : elle a montré concrètement qu'un client sans réponse continue d'envoyer des DISCOVER, puis se rabat sur une adresse `169.254`. Les deux problèmes de configuration, le mot de passe de la base et l'accès au socket MariaDB, se sont réglés en lisant les journaux complets du service.

## 6. Comparaison des technologies

SSH, RDP, VNC et noVNC répondent au même besoin : accéder à une machine à distance. DHCP joue un rôle différent, il est donc traité à part.

| | SSH | RDP | VNC | noVNC |
|---|---|---|---|---|
| Type d'accès | Ligne de commande, transfert de fichiers, tunnels | Session graphique complète | Partage d'un écran graphique | Écran VNC dans un navigateur |
| Port par défaut | TCP 22 | TCP/UDP 3389 | TCP 5900 + n | Port web (6080 dans le TP) |
| Chiffrement natif | Oui | Oui (TLS) | Non dans notre configuration | Non sans certificat |
| Authentification | Mot de passe ou clé publique | Compte Windows, NLA | Mot de passe VNC | Mot de passe VNC |
| Interface graphique nécessaire | Non | Oui | Oui | Oui |
| Client | `ssh` | `mstsc`, Remmina | RealVNC, Remmina | Navigateur |
| Usage typique | Administration de serveurs | Postes Windows | Linux, multiplateforme | Accès sans installation |

Quelques observations tirées des TP :

- **SSH** est l'outil le plus léger et le plus sûr. Il sert aussi à protéger les autres protocoles : nous l'avons utilisé pour sécuriser MariaDB, VNC et noVNC.
- **RDP** est le plus confortable pour un poste Windows et chiffré par défaut, mais il demande une édition Pro et une configuration soignée du pare-feu.
- **VNC** est multiplateforme et simple, mais en connexion directe il fait circuler l'écran, le clavier et le mot de passe en clair.
- **noVNC** supprime l'installation côté client, au prix d'une passerelle supplémentaire (websockify).

**DHCP** ne sert pas à prendre le contrôle d'une machine. C'est un service d'infrastructure qui leur donne leur configuration réseau. Il est complémentaire des autres : pour se connecter en SSH, RDP ou VNC, il faut connaître l'adresse du serveur. C'est pourquoi on donne en général une adresse fixe, ou une réservation DHCP, aux machines qui jouent le rôle de serveur. Nous l'avons constaté pendant les TP : les adresses changeaient d'un réseau à l'autre, et il fallait les relever avec `ip a` ou `ipconfig` avant chaque connexion.

## Conclusion générale

Ces TP nous ont permis de mettre en place les principales solutions d'accès à distance et de comparer leur fonctionnement et leur niveau de sécurité. SSH s'est révélé central : en plus de l'administration à distance, il nous a servi à protéger des services qui circulent en clair, comme une base de données, VNC et noVNC.

Les difficultés rencontrées ont été une part importante du travail : pare-feu Windows et profil réseau pour RDP, display occupé et session Wayland pour VNC, pip bloqué pour noVNC. Elles nous ont appris une méthode de diagnostic simple, que nous avons appliquée à chaque fois : vérifier le réseau, puis le port (`nc`, `ss`, `netstat`), puis le service et ses journaux. Elles montrent aussi qu'il faut adapter une procédure aux versions réellement installées plutôt que de l'appliquer à la lettre.

Le TP DHCP, réalisé à distance, nous a aussi appris à choisir un outil réseau selon le niveau où il agit : un DHCP a besoin du broadcast, donc d'un réseau de niveau 2.

## Références

- Ubuntu Server documentation — *OpenSSH server* : https://documentation.ubuntu.com/server/how-to/security/openssh-server
- Ubuntu Discourse — *SSHd now uses socket-based activation (Ubuntu 22.10 and later)* : https://discourse.ubuntu.com/t/sshd-now-uses-socket-based-activation-ubuntu-22-10-and-later/30189
- OpenBSD manual page — *ssh(1)* (options `-L` et `-i`, fichiers de clés par défaut) : https://man.openbsd.org/ssh
- Microsoft Learn — *Ports used by Remote Desktop Services* : https://learn.microsoft.com/en-us/troubleshoot/windows-server/remote/ports-used-by-rds
- Microsoft Learn — *Configure the Network Level Authentication Setting for a Terminal Server* : https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/ff519182(v=ws.10)
- Oracle — *VirtualBox User Guide, Remote Virtual Machines (VRDP)* : https://docs.oracle.com/en/virtualization/virtualbox/7.1/user/remotevm.html
- IETF — *RFC 6143, The Remote Framebuffer Protocol* : https://www.rfc-editor.org/rfc/rfc6143
- Projet noVNC — dépôt et README : https://github.com/novnc/noVNC
- Ubuntu Manpages — *websockify(1)* : https://manpages.ubuntu.com/manpages/bionic/en/man1/websockify.1.html
- IETF — *RFC 2131, Dynamic Host Configuration Protocol* : https://www.rfc-editor.org/rfc/rfc2131
- ISC — *Kea Administrator Reference Manual, Database Administration* : https://kea.readthedocs.io/en/latest/arm/admin.html
- ZeroTier — *Protocol (VL1 / VL2, émulation Ethernet)* : https://docs.zerotier.com/protocol/
- Tailscale — *Tailscale and the OSI model* : https://tailscale.com/docs/concepts/tailscale-osi
- Microsoft Learn — *DHCP basics* : https://learn.microsoft.com/en-us/windows-server/troubleshoot/dynamic-host-configuration-protocol-basics
