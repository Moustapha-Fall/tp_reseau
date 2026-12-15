#!/usr/bin/env python3
"""Lit spec/matrice-droits.yaml et l'affiche en lignes TAB pour les scripts bash.
Modes : groupes | utilisateurs | partages | attendus
Groupes derives : smb_<partage>_acces (lecture ou ecriture), smb_<partage>_ecriture."""
import re
import sys
import yaml

NOM_OK = re.compile(r"^[a-z_][a-z0-9_-]{0,30}$")
DROITS = {"lecture": 1, "ecriture": 2}


def erreur(msg):
    print(f"ERREUR matrice : {msg}", file=sys.stderr)
    sys.exit(1)


def charger(chemin):
    try:
        with open(chemin, encoding="utf-8") as f:
            data = yaml.safe_load(f)
    except (OSError, yaml.YAMLError) as e:
        erreur(f"lecture impossible de {chemin} : {e}")
    if not isinstance(data, dict):
        erreur("le fichier doit contenir un dictionnaire")
    groupes = data.get("groupes") or []
    users = data.get("utilisateurs") or []
    partages = data.get("partages") or []
    for g in groupes:
        if not NOM_OK.match(str(g)):
            erreur(f"nom de groupe invalide : {g}")
    vus = set()
    for u in users:
        nom = str(u.get("nom", ""))
        if not NOM_OK.match(nom):
            erreur(f"nom d'utilisateur invalide : {nom!r}")
        if nom in vus:
            erreur(f"utilisateur en double : {nom}")
        vus.add(nom)
        for g in u.get("groupes") or []:
            if g not in groupes:
                erreur(f"{nom} : groupe {g} non declare dans 'groupes'")
    for p in partages:
        nom = str(p.get("nom", ""))
        if not NOM_OK.match(nom) or nom == "homes":
            erreur(f"nom de partage invalide : {nom!r}")
        if not str(p.get("chemin", "")).startswith("/srv/samba/"):
            erreur(f"{nom} : le chemin doit etre sous /srv/samba/")
        for r in p.get("acces") or []:
            qui, droit = str(r.get("qui", "")), r.get("droit")
            if droit not in DROITS:
                erreur(f"{nom} : droit inconnu {droit!r}")
            if qui.startswith("@"):
                if qui[1:] not in groupes:
                    erreur(f"{nom} : groupe {qui} non declare")
            elif qui not in vus:
                erreur(f"{nom} : utilisateur {qui} non declare")
    return groupes, users, partages


def droit_de(user, partage):
    """Droit le plus fort accorde a un utilisateur sur un partage."""
    niveau = 0
    for r in partage.get("acces") or []:
        qui = r["qui"]
        if qui == user["nom"] or (qui.startswith("@") and qui[1:] in (user.get("groupes") or [])):
            niveau = max(niveau, DROITS[r["droit"]])
    return {0: "aucun", 1: "lecture", 2: "ecriture"}[niveau]


def main():
    if len(sys.argv) != 3:
        erreur("usage : lire-matrice.py <fichier.yaml> <mode>")
    groupes, users, partages = charger(sys.argv[1])
    mode = sys.argv[2]
    if mode == "groupes":
        for g in groupes:
            print(g)
    elif mode == "partages":
        for p in partages:
            chiff = "oui" if p.get("chiffrement") == "obligatoire" else "non"
            print(f"{p['nom']}\t{p['chemin']}\t{chiff}")
    elif mode == "utilisateurs":
        for u in users:
            unix = list(u.get("groupes") or [])
            for p in partages:
                d = droit_de(u, p)
                if d != "aucun":
                    unix.append(f"smb_{p['nom']}_acces")
                if d == "ecriture":
                    unix.append(f"smb_{p['nom']}_ecriture")
            print(f"{u['nom']}\t{','.join(unix)}")
    elif mode == "attendus":
        noms = [u["nom"] for u in users]
        for u in users:
            for p in partages:
                print(f"{u['nom']}\t{p['nom']}\t{droit_de(u, p)}")
            print(f"{u['nom']}\t{u['nom']}\tecriture")
            autres = [n for n in noms if n != u["nom"]]
            if autres:
                print(f"{u['nom']}\t{autres[0]}\taucun")
    else:
        erreur(f"mode inconnu : {mode}")


if __name__ == "__main__":
    main()
