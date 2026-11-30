# Désinstaller des applications et retirer leurs configurations

[Accueil](../README.md) · [Utiliser les scripts](utilisation.md) · [Tous les guides](../README.md#choisir-un-script)

`09 - purge_applications.sh` détecte les applications de son catalogue au
démarrage. Lance-le depuis le compte CachyOS concerné. La simulation est le
mode par défaut et affiche les cibles sans sudo ni écriture.

## Choisir les applications

```bash
bash "09 - purge_applications.sh"
bash "09 - purge_applications.sh" --list
```

Sans argument, le script affiche l’état des paquets du catalogue Pacman et
propose une sélection par numéros ou par noms.

| Saisie | Sélection |
| --- | --- |
| `1` ou `haruna` | Haruna, s’il est installé et admissible |
| `tout` ou `pacman` | Toutes les entrées installées et admissibles du catalogue |
| Entrée ou `q` | Annuler la sélection |

`--list` affiche seulement l’inventaire. Les paquets hors catalogue restent
accessibles avec `--pacman` et ne sont pas compris dans `tout`.

Haruna figure dans le catalogue. Pour ajouter des applications,
modifie `NATIVE_CATALOGUE` (format `paquet` ou
`paquet:chemin-de-configuration`) au début du script. Le chemin de configuration
est relatif à `XDG_CONFIG_HOME` (par défaut `~/.config`). Haruna cible `haruna`.

## Fournir des cibles par arguments

```bash
bash "09 - purge_applications.sh" --help
pacman -Qq
```

Pour chaque application, identifier son nom exact Pacman et relever aussi
le nom du fichier ou du dossier de configuration sous `~/.config`, ou sous `XDG_CONFIG_HOME` s’il est défini.
Par exemple, `--config mon-application/reglages.toml` peut viser un fichier
précis. Les options sont répétables pour préparer plusieurs applications.

### Exemple avec Haruna

Pour le paquet natif `haruna`, cibler aussi le dossier de réglages `haruna`
sous `~/.config` ou `XDG_CONFIG_HOME`.
[Paquet CachyOS](https://packages.cachyos.org/package/cachyos-extra-v4/x86_64_v4/haruna) ·
[Réglages Haruna](https://www.mail-archive.com/kde-bugs-dist%40kde.org/msg1120972.html)

```bash
bash "09 - purge_applications.sh" --dry-run --pacman haruna --config haruna
```

Le plan sépare les fichiers `/etc` recensés par Pacman des configurations
personnelles. Avec des cibles explicites, ajouter `--config` pour sélectionner
les réglages à mettre de côté.

## Appliquer et lire le rapport

Fermer les applications visées. Après la simulation, relancer avec `--apply`
et refaire la sélection, ou reprendre les mêmes cibles en arguments. Taper
`PURGER` lorsque le plan affiché est correct.

Le plan natif utilise `pacman -R --print` pour vérifier la transaction sans
désinstaller les paquets. L’option `-n` est utilisée à l’étape du retrait.

1. Le script crée un dossier privé `~/.cachyos-purge.*` et archive les fichiers
   existants de `/etc` déclarés par les paquets demandés. Les fichiers déclarés
   mais absents sont ignorés. Un parent symbolique arrête l’archivage.
2. Avant de désinstaller, il copie aussi les configurations personnelles dans
   `avant-personnel/` et prépare `restaurer.sh` et `RETOUR-ARRIERE.txt`.
   Il désinstalle ensuite les paquets Pacman explicitement demandés avec `-Rn` et
   les confirmations natives. Pacman garde ses contrôles de dépendances.
   Cette option désactive la création de nouveaux fichiers `.pacsave` pendant la désinstallation.
3. Après vérification des retraits, il déplace les configurations personnelles
   vers `fichiers/` dans la sauvegarde. Les liens Stow sélectionnés sont
   déplacés comme liens. La source du lien reste à son emplacement.

La purge couvre les paquets explicitement choisis, leurs fichiers gérés par
le gestionnaire et les configurations décrites dans le plan. Les données
et caches hors des chemins sélectionnés sont conservés. Les dépendances orphelines,
anciens `.pacsave` et fichiers générés hors du périmètre nécessitent un examen
séparé. [Manuel Pacman](https://man.archlinux.org/man/pacman.8.en#REMOVE_OPTIONS_(APPLY_TO_-R))

## Revenir en arrière

Le rapport indique le dossier de sauvegarde. Les inventaires donnent les noms
et versions Pacman et les chemins personnels prévus.
Un échec peut laisser une désinstallation partielle. Relire le rapport et
l’état des gestionnaires avant de relancer ou de réinstaller.

- Pour les configurations personnelles, examiner puis lancer
  `bash /chemin/de/la/sauvegarde/restaurer.sh`, sans sudo, depuis le compte original.
  La saisie de `RESTAURER` est requise. Les destinations existantes et les parents
  symboliques sont refusés. Les fichiers déplacés sont prioritaires ; la copie
  `avant-personnel/` permet aussi une récupération après interruption.
  Ce script de récupération n’installe aucun paquet.
- Pour les fichiers natifs, lire d’abord le contenu de `etc.tar.gz` avec
  `tar -tzf`. Réinstaller le paquet souhaité, puis comparer et restaurer
  seulement les fichiers nécessaires.
- La sauvegarde archive les fichiers `/etc` recensés et les configurations
  déplacées. Les logiciels, leurs anciennes versions et les configurations
  natives hors de `/etc` dépendent des gestionnaires ou d’une sauvegarde
  système existante.
