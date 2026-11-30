# Ajouter le dépôt master-archrepo

[Accueil](../README.md) · [Utiliser les scripts](utilisation.md) · [Tous les guides](../README.md#choisir-un-script)

`08 - install-master-archrepo.sh` prépare le dépôt public qui distribue
SambaPilot et DotfilePilot sur CachyOS x86_64. Il ne les installe pas.
La simulation est le mode par défaut ; elle n’utilise ni sudo ni réseau
et ne crée aucun fichier.

## Examiner puis ajouter

Obtenir l’empreinte primaire OpenPGP complète auprès du propriétaire de la clé,
par un canal de confiance distinct du téléchargement. Elle contient 40 ou
64 caractères hexadécimaux. Remplacer `EMPREINTE_VERIFIEE` dans les exemples :

```bash
bash "08 - install-master-archrepo.sh" --help
bash "08 - install-master-archrepo.sh" --dry-run EMPREINTE_VERIFIEE
```

Cet aperçu lit la configuration locale. Il ne prouve pas la disponibilité du
serveur ni la validité de ses signatures. Aucun outil manquant n’est installé.

Pour appliquer volontairement le plan, depuis un terminal :

```bash
sudo bash "08 - install-master-archrepo.sh" --apply EMPREINTE_VERIFIEE
```

La saisie d’`APPLIQUER` autorise les téléchargements, les sauvegardes et les
modifications de confiance annoncées. Un refus intervient avant toute écriture.
Le script utilise notamment `curl`, `gpg`, `gpgv`, `pacman-conf`, `pacman-key`,
`tar` et `flock`. Il revalide la configuration après confirmation et prend un
verrou contre une seconde exécution simultanée.

## Effets et vérifications

1. Lire `/etc/pacman.conf` avec `pacman-conf`, y compris ses `Include`.
   Un dépôt du même nom avec un serveur différent bloque le script.
2. Télécharger par HTTPS la clé, la base du dépôt et sa signature, avec des
   délais bornés. Comparer l’empreinte primaire complète et vérifier la signature
   de la base avant toute modification du trousseau Pacman.
3. Sauvegarder le trousseau et la configuration, préparer la section avec
   `SigLevel = Required TrustedOnly`, puis vérifier la proposition.
4. Importer et signer localement la clé, puis remplacer atomiquement la
   configuration si nécessaire. Vérifier le serveur final avec `pacman-conf`.

Signer localement une clé modifie la confiance Pacman ; ce n’est pas seulement
un ajout de texte. La présence d’une signature valide ne constitue pas une
revue du code des logiciels du dépôt.

L’installation des applications reste séparée et comprend une mise à jour
complète, à examiner et autoriser distinctement :

```bash
sudo pacman -Syu master-archrepo/sambapilot master-archrepo/dotfilepilot
```

Les installateurs natifs du dépôt refusent les sources tierces lors de leurs
transactions système. Aucun ne désactive automatiquement master-archrepo.

## Sauvegarde et retour arrière

Le dossier privé `/var/tmp/cachyos-master-archrepo.*` reste disponible après
succès ou échec. Il contient `pacman.conf.avant`, la proposition, les fichiers
téléchargés et `RETOUR-ARRIERE.txt`. `trousseau-avant.tar`, créé avant import,
conserve le trousseau avec ACL et attributs étendus, hors sockets et verrous.
Les fichiers temporaires de préparation dans `/etc` sont nettoyés séparément.

Pour la configuration, comparer la sauvegarde et le fichier actuel avant de
restaurer. Ne pas écraser d’autres modifications intervenues depuis l’opération.
Restaurer `pacman.conf` ne retire pas la clé ni sa signature locale.

Une erreur après import peut laisser la clé ajoutée sans le dépôt configuré.
Examiner l’empreinte et ses autres usages avant tout retrait. Ne pas extraire
l’archive sur un trousseau utilisé ni écraser des changements de confiance
ultérieurs. Préparer une récupération séparée après arrêt des opérations de
gestion des paquets. Les paquets déjà installés ne sont pas retirés.
[Manuel pacman-key](https://man.archlinux.org/man/pacman-key.8).
