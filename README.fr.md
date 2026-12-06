# gdm-pin-unlock

[![CI](https://github.com/maximeallanic/gdm-pin-unlock/actions/workflows/ci.yml/badge.svg)](https://github.com/maximeallanic/gdm-pin-unlock/actions/workflows/ci.yml)
[![Licence : MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

[English](README.md) | Français

> **Bêta : testé sur une seule machine.** Cet outil modifie les piles PAM de votre écran de connexion. Il a tourné
> sur un seul portable Debian testing ; les autres systèmes ne sont couverts que par des tests en conteneur, pas
> par de vrais bureaux. Lancez d'abord `--dry-run`, et gardez une console texte (**Ctrl+Alt+F3**) ouverte avec
> `sudo` pendant l'essai pour pouvoir revenir en arrière. Un PIN est plus faible qu'un mot de passe et n'est pas
> lié au matériel : lisez le [modèle de sécurité](docs/security.md) avant d'installer.

**Un code PIN pour l'écran de verrouillage GNOME et l'écran de connexion GDM, sur Debian et Ubuntu.** Tapez un code
numérique court au lieu de votre mot de passe pour retrouver votre bureau. Cinq codes faux d'affilée coupent le PIN
jusqu'au prochain déverrouillage par mot de passe ou empreinte. Le mot de passe et l'empreinte marchent toujours, et
rien ne change hors de GDM : `sudo`, les consoles texte et SSH demandent toujours le mot de passe.

```sh
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash -s -- --dry-run
```

**Cette ligne refuse de s'exécuter tant que la v0.1.0 n'est pas publiée.** L'installation en une ligne ne lance
qu'une version dont l'empreinte SHA-256 est écrite dans `install.sh`, et aucune n'y est encore. En attendant, passez
par un clone :

```sh
git clone https://github.com/maximeallanic/gdm-pin-unlock.git && cd gdm-pin-unlock && ./install.sh --dry-run
```

`--dry-run` ne change rien. Il vérifie le système, affiche la modification exacte de `/etc/pam.d` et rejoue 11
scénarios de connexion sur des copies de vos propres piles PAM. Voici ce qu'il a affiché dans un conteneur Debian
testing avec les piles GDM d'origine :

<p align="center">
  <img src="docs/assets/dry-run.svg" width="900"
       alt="Sortie de ./install.sh --dry-run (en anglais). Vérification du système : distribution debian, PIN pour
            alice, piles GDM d'origine Debian/Ubuntu, common-auth ne contient rien qu'un PIN ne doive pas sauter. Puis
            le diff exact de /etc/pam.d/gdm-password et /etc/pam.d/gdm-fingerprint, la liste des nouveaux fichiers
            appartenant à root, et le banc de scénarios : 11 scénarios, de « le bon PIN déverrouille » à « un compte
            sans PIN se déverrouille toujours avec le mot de passe », tous ok. Dernière ligne : essai à blanc, rien
            n'a été changé.">
</p>

*Dernière image de l'enregistrement [docs/assets/dry-run.cast](docs/assets/dry-run.cast) (à lire avec
`asciinema play`), rendue avec svg-term-cli.*

Si le diff et les scénarios vous conviennent, relancez la même commande sans `--dry-run`. Elle demande le PIN deux
fois, puis `sudo` une fois.

## Ce qu'il protège, ce qu'il ne protège pas

Un PIN est plus court qu'un mot de passe. Lisez ce tableau avant d'installer ; le modèle de menace complet est dans
[docs/security.md](docs/security.md) (en anglais).

| | |
|---|---|
| **Le PIN n'ouvre que les deux écrans de GDM** | L'écran de verrouillage GNOME et l'écran de connexion GDM. `sudo`, les fenêtres polkit, `su`, les consoles texte, SSH et le changement de mot de passe demandent toujours le mot de passe. |
| **4 essais par visite, puis le PIN est coupé** | Cinq échecs d'affilée coupent le PIN, sans minuterie, et le blocage survit au redémarrage. Tout déverrouillage réussi remet le compte à zéro : quelqu'un qui peut revenir entre deux de vos déverrouillages a 4 essais à chaque fois. Contre un PIN de 6 chiffres tiré au hasard, cela fait 1 chance sur 250 000 par visite. |
| **Le compteur ne peut pas vous enfermer dehors** | Il a son propre dossier et ne coupe que le PIN. Votre mot de passe n'est jamais bloqué par lui. |
| **Le PIN ne déverrouille pas le trousseau** | Après un redémarrage, une connexion par PIN laisse le trousseau GNOME verrouillé (il est chiffré avec votre mot de passe) : GNOME demande le mot de passe la première fois qu'une application a besoin d'un secret enregistré. Mot de passe une fois après le démarrage, PIN sur l'écran de verrouillage. |
| **Hors ligne, aucun PIN ne tient** | Le fichier d'empreintes yescrypt n'est lisible que par root. Quiconque peut le lire (root, ou quelqu'un qui tient un disque non chiffré) essaie tous les PIN de 6 chiffres en environ 28 heures de calcul sur un cœur. Chiffrez le disque et ne reprenez pas le code de votre carte bancaire. Windows et ChromeOS protègent leur PIN derrière une puce TPM ou de sécurité ; GDM n'a rien d'équivalent aujourd'hui. |
| **La connexion à distance est refusée** | Si GNOME Remote Desktop sert l'écran de connexion en RDP, le PIN marcherait à travers le réseau : l'installation refuse, sauf avec `--allow-remote-login`. |
| **Pas lié au matériel** | Aucune puce TPM ni de sécurité derrière ce PIN : l'empreinte est un fichier réservé à root et la limite de 4 essais est appliquée par logiciel. Qui peut exécuter du code en root, ou lire le disque, n'est pas arrêté. |
| **Garde** | Si un paquet modifie `common-auth` après l'installation (un second facteur, par exemple), un crochet apt et une unité systemd le détectent et retirent le PIN des piles GDM jusqu'à la réinstallation. Le banc de scénarios remplace `pam_unix` par `pam_pwdfile` ; le vrai `pam_unix` est testé en conteneur par la CI. |
| **Non couvert** | Quelqu'un qui vous regarde taper, un enregistreur de frappe matériel, les verrouilleurs d'écran autres que celui de GNOME. |

## Pourquoi celui-ci

GNOME n'a pas de PIN : les demandes sont ouvertes chez [gnome-shell](https://gitlab.gnome.org/GNOME/gnome-shell/-/issues/2505)
et [GDM](https://gitlab.gnome.org/GNOME/gdm/-/issues/759). La réponse habituelle sur les forums est d'ajouter
`pam_pwdfile` à la main. Cette recette échoue de façons connues : une empreinte rapide à casser (celle qui circule
[utilise MD5](https://discuss.cachyos.org/t/trying-to-add-a-pin-code-using-pam-pwdfile/20072)), aucune limite
d'essais, un PIN qui marche à la connexion mais pas sur l'écran de verrouillage, et une modification de
`/etc/pam.d` qui empêche de se connecter. Cet outil fait le même travail avec quelques règles :

- **Vous voyez la modification avant qu'elle soit faite.** Le diff PAM exact, puis 11 scénarios rejoués avec les
  vrais modules PAM sur des copies de *vos* piles, sous votre compte, sans root : bon PIN, mot de passe avec une seule
  invite, blocage, retour à la normale, PIN d'un autre compte refusé. Un seul échec et rien n'est écrit.
- **Uniquement des modules Debian d'origine.** `pam_pwdfile` (un module de 250 lignes, relu pour ce projet),
  `pam_faillock` et `pam_exec` de Linux-PAM. Aucun module PAM compilé à partir des sources.
- **Il refuse ce qu'il ne sait pas rendre sûr.** Un bon PIN saute la suite de la pile GDM. Si `common-auth` contient
  un second facteur, un blocage système, des comptes réseau ou un stockage déverrouillé par le mot de passe,
  l'installation s'arrête et dit pourquoi
  ([détails](docs/security.md#what-a-right-pin-skips-and-why-the-installer-refuses-some-systems), en anglais).
- **Tout changement peut être annulé.** Une sauvegarde de `/etc/pam.d`, des écritures atomiques, une restauration
  automatique si la vérification après écriture échoue, et un `uninstall` qui rend les piles d'origine à l'octet près.

## Comment l'installation vous garde la possibilité de vous connecter

1. Vérifie la distribution, votre compte, les deux piles GDM, `common-auth` et la connexion à distance de GNOME.
2. Propose d'installer `libpam-pwdfile` et `whois` (pour `mkpasswd`) avec `apt-get`.
3. Affiche le diff exact de `/etc/pam.d/gdm-password` et `/etc/pam.d/gdm-fingerprint`.
4. Rejoue les 11 scénarios sur des copies de vos piles. Un seul échec arrête l'installation.
5. Demande le PIN deux fois : 6 chiffres ou plus par défaut, `--min-length 4` autorise 4. Chiffres ASCII `0` à `9`
   seulement, que toute disposition de clavier sait taper ; les PIN dans d'autres systèmes de chiffres sont refusés.
6. Avec `sudo` : refuse si une pile a changé depuis l'aperçu, sauvegarde `/etc/pam.d`, écrit les fichiers, lance
   `verify`, remet les piles en place en cas d'échec, et affiche la commande qui annule tout.

Options : `--dry-run`, `--user NOM`, `--min-length N`, `--allow-remote-login`, `--yes`. Voir `./install.sh --help`.

## Utiliser

```sh
gdm-pin-unlock verify                 # tout est-il comme l'installation l'a laissé ?
sudo gdm-pin-unlock set-pin           # changer votre PIN (--user NOM pour quelqu'un d'autre)
sudo gdm-pin-unlock remove-pin        # retirer votre PIN, garder l'installation pour les autres comptes
sudo gdm-pin-unlock uninstall         # retour aux piles de la distribution, à l'octet près (--dry-run pour voir)
gdm-pin-unlock test                   # rejouer les scénarios sur des copies de /etc/pam.d, sans root
```

## Distributions prises en charge

L'installation décide d'après ce qu'elle lit sur votre machine ; ce tableau dit où cela a été vérifié.

| Distribution | État |
|---|---|
| Debian 12, 13 et testing | Prise en charge, test de bout en bout en CI |
| Ubuntu 22.04 et 24.04 LTS | Prise en charge, test de bout en bout en CI (`libpam-pwdfile` est dans universe) |
| Dérivées avec GDM et les piles d'origine (Zorin OS, Pop!_OS avec GNOME...) | Acceptées si les vérifications passent ; non testées |
| Linux Mint et autres dérivées sans GDM | Refusées : pas de pile `gdm-password` |
| Fedora, RHEL et leurs recompilations | Refusées : `pam_pwdfile` n'est pas empaqueté |
| Arch Linux | Refusée : sa pile GDM partage le blocage du système, qu'un PIN contournerait |

Le test en CI place les piles `gdm3` d'origine dans un conteneur, sans GDM lui-même ; sur un bureau, les scénarios
tournent sur vos propres piles avant toute écriture. Raisons et détails : [docs/distributions.md](docs/distributions.md)
(en anglais).

## En cas de problème

L'outil ne modifie que les deux services de GDM, donc une console texte accepte toujours votre mot de passe : faites
**Ctrl+Alt+F3**, connectez-vous, lancez `sudo gdm-pin-unlock uninstall` (ou la commande d'annulation affichée par
l'installation), puis revenez avec **Ctrl+Alt+F1**. PIN qui ne marche plus, mise à jour de paquet, secours depuis une
clé USB : [docs/recovery.md](docs/recovery.md) (en anglais).

## Questions fréquentes

**Pourquoi GNOME me demande-t-il mon mot de passe après une connexion par PIN ?** Le trousseau est chiffré avec votre
mot de passe, et un PIN ne peut pas l'ouvrir. Connectez-vous avec le mot de passe après le démarrage ; le PIN sert à
l'écran de verrouillage. Ne donnez pas un mot de passe vide au trousseau pour éviter la question : tous les secrets
enregistrés seraient stockés en clair.

**Puis-je utiliser le PIN pour `sudo` ?** Non, c'est voulu. Seuls les deux services de GDM sont modifiés.

**Que se passe-t-il après 5 codes faux ?** Le PIN cesse de marcher, sans minuterie et même après un redémarrage,
jusqu'au prochain déverrouillage par mot de passe ou empreinte. Les mots de passe faux tapés dans le champ de GDM
comptent aussi, puisqu'ils passent d'abord par la vérification du PIN. Votre mot de passe n'est jamais bloqué par ce
compteur.

**Un PIN de 4 chiffres est-il possible ?** Avec `--min-length 4`. Un PIN de 4 chiffres tiré au hasard laisse à un
visiteur 1 chance sur 2 500 par visite, et hors ligne tous les PIN de 4 chiffres s'essaient en environ 17 minutes
de calcul sur un cœur. L'installation refuse un chiffre répété et les suites comme `123456` ; elle ne peut pas savoir
quelles dates comptent pour vous, alors choisissez des chiffres sans signification.

**Est-ce que ça marche avec KDE, SDDM, LightDM ou un autre verrouilleur d'écran ?** Non. Seulement GDM et l'écran de
verrouillage GNOME, qui passe par le service `gdm-password` de GDM.

**Est-ce que ça marche avec l'empreinte digitale ?** Oui. Un déverrouillage par empreinte remet aussi le compteur du
PIN à zéro.

**Une mise à jour peut-elle le casser ?** Une mise à jour qui remplace `/etc/pam.d/gdm-password` ou modifie
`common-auth` peut retirer le PIN ou le rendre dangereux. `gdm-pin-unlock verify` détecte les deux cas ; voir
[docs/recovery.md](docs/recovery.md#the-pin-stopped-working) (en anglais).

**Existe-t-il d'autres façons d'avoir un PIN ?** [ZorinPin](https://github.com/Hersenpap206/ZorinPin) (Zorin OS,
Ubuntu, Debian) fournit son propre module PAM et une fenêtre de réglages, et bloque le PIN 300 secondes par défaut
après 5 échecs. [fedora-gdm-pin-login](https://github.com/Abrenner-1/fedora-gdm-pin-login) le fait sur Fedora avec
`pam_userdb`. [pam_pinlock](https://github.com/saltnpepper97/pam_pinlock) vise hyprlock, KDE, SDDM, `sudo` et
polkit. Celui-ci n'utilise que des modules Debian d'origine, garde le PIN bloqué jusqu'à un déverrouillage par mot de
passe ou empreinte, et vous montre le diff PAM et le résultat des scénarios avant d'écrire quoi que ce soit.

## Documentation (en anglais)

- [Fonctionnement](docs/how-it-works.md) : les lignes PAM une par une, les fichiers, le banc de scénarios.
- [Modèle de sécurité](docs/security.md) : ce que coûte un PIN, ce que l'outil garantit, ce qu'il ne couvre pas.
- [Distributions](docs/distributions.md) : ce qui est pris en charge, ce qui est refusé et pourquoi.
- [Annuler et se dépanner](docs/recovery.md) : désinstaller, PIN bloqué, mise à jour de paquet, revenir par une
  console.

## Contribuer

Le plus utile aujourd'hui est un retour depuis un vrai bureau : lancez l'essai à blanc, puis l'installation, et
[ouvrez un ticket](https://github.com/maximeallanic/gdm-pin-unlock/issues) avec votre distribution et la sortie de
`gdm-pin-unlock verify`. Ne collez jamais le contenu du fichier de PIN. Rapports de bogue, essais sur d'autres
systèmes et correctifs sont bienvenus : voir [CONTRIBUTING.md](CONTRIBUTING.md). Les failles de sécurité se signalent
en privé, voir [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE) © 2026 Maxime Allanic. Le matériel tiers (fichiers de test copiés de paquets Debian et Ubuntu) est
listé dans [NOTICE.md](NOTICE.md). Projet indépendant, qui ne fait partie ni de GDM ni du projet GNOME.
