# gdm-pin-unlock

Un code PIN pour l'écran de verrouillage GNOME et l'écran de connexion GDM, sur Debian et Ubuntu.

Tapez un code numérique court à la place de votre mot de passe pour déverrouiller votre session. Après 5 essais
faux d'affilée, le PIN ne marche plus jusqu'au prochain déverrouillage par mot de passe ou empreinte. Le mot de passe
et l'empreinte marchent toujours, et rien ne change hors de GDM : `sudo`, les consoles texte et SSH demandent
toujours le mot de passe.

[English](README.md)

## Installer

```sh
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash -s -- --dry-run
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash
```

La première ligne ne change rien : elle affiche les vérifications, la modification exacte de `/etc/pam.d` et le
résultat des scénarios de test sur votre machine ([enregistrement d'un essai à blanc](docs/assets/dry-run.cast), fait
dans un conteneur Debian testing avec les piles GDM d'origine ; à lire avec `asciinema play`). La seconde installe. Lancez-la avec votre compte habituel ; elle
demande `sudo` une seule fois, à la fin.

L'installation en une ligne télécharge une version publiée dont l'empreinte SHA-256 est écrite dans `install.sh`, et
refuse tout le reste. Depuis un clone, `./install.sh` fait la même chose avec les fichiers que vous avez sous les yeux.

Dans l'ordre, l'installation :

1. vérifie la distribution, votre compte, les deux piles GDM, `common-auth` et la connexion à distance de GNOME, et
   refuse ce qu'elle ne sait pas rendre sûr ([pourquoi](docs/security.md#what-a-right-pin-skips-and-why-the-installer-refuses-some-systems)) ;
2. propose d'installer `libpam-pwdfile` et `whois` (pour `mkpasswd`) avec `apt-get` ;
3. affiche le diff exact de `/etc/pam.d/gdm-password` et `/etc/pam.d/gdm-fingerprint` ;
4. rejoue 11 scénarios (bon PIN, mot de passe, codes faux, blocage, retour à la normale, autres comptes...) sur des
   **copies de vos propres piles** avec les vrais modules PAM, sous votre compte, sans root. Un seul échec arrête
   tout ;
5. demande le PIN deux fois (6 chiffres ou plus par défaut ; `--min-length 4` autorise 4) ;
6. avec `sudo` : sauvegarde `/etc/pam.d`, écrit les fichiers, vérifie le résultat et affiche la commande qui annule
   tout.

Options : `--dry-run`, `--user NOM`, `--min-length N`, `--allow-remote-login`, `--yes`. Voir `./install.sh --help`.

## Utiliser

```sh
gdm-pin-unlock verify                 # tout est-il comme l'installation l'a laissé ?
sudo gdm-pin-unlock set-pin           # changer votre PIN (--user NOM pour quelqu'un d'autre)
sudo gdm-pin-unlock remove-pin        # retirer votre PIN, garder l'installation pour les autres comptes
sudo gdm-pin-unlock uninstall         # retour aux piles de la distribution, à l'octet près (--dry-run pour voir)
gdm-pin-unlock test                   # rejouer les scénarios sur des copies de /etc/pam.d, sans root
```

## À savoir avant d'installer

- **Le trousseau.** Une connexion par PIN après un redémarrage ne déverrouille pas le trousseau GNOME (il est chiffré
  avec votre mot de passe) : GNOME demande le mot de passe la première fois qu'une application a besoin d'un secret
  enregistré. Mot de passe une fois après le démarrage, PIN sur l'écran de verrouillage.
  [Détails](docs/security.md#the-pin-and-the-gnome-keyring) (en anglais).
- **Un PIN est court.** À l'écran, le blocage laisse 4 essais à un attaquant entre deux de vos déverrouillages. Hors
  ligne, quiconque peut lire le fichier d'empreintes (lisible par root seul) retrouve un PIN de 6 chiffres en
  environ une journée de calcul : chiffrez le disque et ne reprenez pas le code de votre carte bancaire.
  [Modèle de menace](docs/security.md) (en anglais).
- **Chiffres seulement**, `0` à `9` ASCII, que toute disposition de clavier sait taper ; les PIN dans d'autres
  systèmes de chiffres sont refusés.

## Systèmes pris en charge

Debian 12, 13 et testing, Ubuntu 22.04 et 24.04 (testés de bout en bout en CI), et les dérivées dont les piles GDM
sont celles d'origine. Fedora et Arch Linux sont refusées, avec la raison affichée : Fedora ne fournit pas
`pam_pwdfile`, et la pile GDM d'Arch partage le blocage du système, qu'un PIN contournerait. Voir
[docs/distributions.md](docs/distributions.md) (en anglais).

## Documentation (en anglais)

- [Fonctionnement](docs/how-it-works.md) : les lignes PAM une par une, les fichiers, le banc de scénarios.
- [Modèle de sécurité](docs/security.md) : ce que coûte un PIN, ce que l'outil garantit, ce qu'il ne couvre pas.
- [Distributions](docs/distributions.md) : ce qui est pris en charge, ce qui est refusé et pourquoi.
- [Annuler et se dépanner](docs/recovery.md) : désinstaller, PIN bloqué, mise à jour de paquet, revenir par une
  console.

## Contribuer

Rapports de bogue, essais sur d'autres systèmes et correctifs sont bienvenus : voir [CONTRIBUTING.md](CONTRIBUTING.md).
Les failles de sécurité se signalent en privé, voir [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE). Le matériel tiers (fichiers de test copiés de paquets Debian et Ubuntu) est listé dans
[NOTICE.md](NOTICE.md).
