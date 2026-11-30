# Utiliser Thunar par défaut avec MangoWM et Noctalia

[Accueil](../README.md) · [Utiliser les scripts](utilisation.md)

`12 - thunar_default.sh` prépare Thunar comme gestionnaire de fichiers par défaut
pour le compte courant. **Dolphin et `cachyos-mango-noctalia` restent installés.**
Leurs réglages et leurs mises à jour restent disponibles.
Le moteur Python est intégré dans ce fichier : aucun auxiliaire de `scripts/`
n'est nécessaire. Le fichier peut être copié seul ; Python 3 reste requis.

## Examiner puis appliquer

Depuis le dépôt, dans un terminal de la session MangoWM concernée, sans sudo :

```bash
bash "12 - thunar_default.sh" --dry-run
```

Sans option, le script effectue également une simulation : lectures seulement,
sans sauvegarde créée, téléchargement, sudo ni modification des réglages.
Python 3, Pacman, `pacman-conf` et `xdg-mime` doivent déjà être disponibles.
`WAYLAND_DISPLAY` doit être défini et `XDG_CURRENT_DESKTOP` doit identifier
`mango` ou `mangowm`. Une autre session ou une valeur inconnue est refusée.

Après examen du plan, pour appliquer volontairement :

```bash
bash "12 - thunar_default.sh" --apply
```

- Si des paquets manquent, `INSTALLER` autorise la sauvegarde puis
  `sudo pacman -Syu --needed` avec les cibles affichées. Cette commande peut
  mettre à jour **tout le système**, télécharger des paquets et exécuter leurs
  hooks. Les confirmations Pacman restent actives. Une sauvegarde système est
  nécessaire pour revenir sur une mise à jour complète.
- Après cette installation éventuelle, le script relit le plan.
  `CONFIGURER` autorise ensuite les adaptations personnelles.
- Si tous les paquets sont présents, seule la confirmation `CONFIGURER` est
  nécessaire, sans sudo. Un état déjà conforme ne crée pas de sauvegarde.

Par défaut, seul `thunar` est requis. S’il est déjà installé, changer les
préférences ne déclenche aucune installation ni mise à jour système.
Les compléments sont un choix séparé :

```bash
bash "12 - thunar_default.sh" --dry-run --complements
bash "12 - thunar_default.sh" --apply --complements
```

Ce choix ajoute `gvfs`, `gvfs-smb`, `tumbler`, `ffmpegthumbnailer`,
`thunar-archive-plugin`, `file-roller`, `thunar-volman` et `catfish` aux paquets
à vérifier. Aucun service ni partage Samba n’est configuré.
Les dépôts et bases Pacman locales sont vérifiés uniquement si une installation
est nécessaire. Un dépôt tiers/de test ou un paquet introuvable bloque alors
la transaction. Une simple adaptation des préférences fonctionne sans changer
les dépôts. Aucun AUR ni rafraîchissement isolé `-Sy` n’est utilisé.
Un verrou empêche deux applications simultanées des préférences.

## Réglages adaptés

- MangoWM : le script lit `~/.config/mango/config.conf` et ses sources littérales,
  puis remplace les commandes simples `spawn, dolphin` par `spawn, thunar`.
  Cela couvre notamment Super+E dans la configuration du dépôt. Les commentaires
  sont conservés. Les sources facultatives absentes sont ignorées ; les sources
  dynamiques et commandes personnalisées non reconnues demandent un examen manuel.
- Noctalia : les références exactes à Dolphin dans `config.toml`, `settings.json`
  et `plugins.json`, lorsqu’ils existent, sont adaptées sans réécrire leur format.
  Un identifiant épinglé `org.kde.dolphin.desktop` devient `thunar.desktop`.
  Les références complexes non reconnues arrêtent le script avant adaptation.
- Dossiers : `xdg-mime default thunar.desktop inode/directory` demande l’ouverture
  des dossiers avec Thunar ; `xdg-mime query default inode/directory` vérifie
  l’association retournée.

Les chemins `XDG_CONFIG_HOME` et `XDG_DATA_HOME` sont respectés s’ils sont sous
le dossier personnel. Avec Stow, les **cibles réelles des fichiers** sont
affichées, sauvegardées et modifiées ; les liens restent en place. Cela peut
modifier les sources de ton dépôt de dotfiles sur la machine cible.
Un lien vers un fichier hors du dossier personnel est refusé.

Fermer les réglages Noctalia pendant l’opération pour éviter les écritures
concurrentes. Après adaptation, recharger MangoWM avec le raccourci habituel
(Super+R dans le dépôt). Vérifier Super+E, l’ouverture d’un dossier et les
éventuelles applications épinglées dans Noctalia. Les commandes personnalisées
de plugins ou d’autres applications ne sont pas toutes couvertes par ces fichiers.

Le script ne remplace pas les dialogues de sélection de fichiers des applications,
ne redémarre pas Noctalia, ne lance pas Thunar et ne recharge pas MangoWM lui-même.
Une association XDG correcte ne prouve pas que chaque application utilise cette
association : un lanceur peut appeler directement son propre gestionnaire.

## Sauvegarde et retour arrière

Le dossier privé `~/.cachyos-thunar-*` contient les fichiers modifiés, les
associations MIME existantes, la liste des fichiers initialement absents,
l’inventaire des paquets et `RETOUR-ARRIERE.txt`. Un éventuel sous-dossier
`apres-installation/` garde les réglages relus après la mise à jour, avant
adaptation. Le bilan est affiché dans le terminal après réussite, refus ou erreur.

Pour revenir seulement à Dolphin pour l’ouverture des dossiers, si son lanceur
est installé :

```bash
xdg-mime default org.kde.dolphin.desktop inode/directory
xdg-mime query default inode/directory
```

Pour les raccourcis et références Noctalia, examiner les chemins dans
`configurations.txt`, puis restaurer les copies voulues depuis `fichiers/`.
Avec Stow, restaurer la cible réelle sauvegardée en conservant le lien.
Pour un fichier MIME initialement absent, mettre de côté le fichier créé avant
de revenir à l’état antérieur. Recharger MangoWM après restauration.

Une interruption peut laisser l’installation ou une partie des réglages
effectuée. Il n’y a pas de retour arrière automatique ; examiner le bilan et
la sauvegarde avant de reprendre. Les paquets installés restent disponibles.

## Validation et références

Les tests utilisent des dossiers temporaires et des commandes simulées : ils
contrôlent les confirmations, la conservation de Dolphin, les sauvegardes,
les liens Stow et les refus de plans modifiés. Ils ne valident pas l’installation
réelle, les hooks Pacman, `xdg-mime` réel ou l’interface MangoWM/Noctalia.

```bash
python3 -B -m unittest discover -s tests -p test_thunar_default.py -v
```

- [Paquets CachyOS](https://packages.cachyos.org/)
- [Thunar et ses compléments dans Arch](https://archlinux.org/packages/extra/x86_64/thunar/)
- [Lanceur thunar.desktop fourni par le paquet](https://archlinux.org/packages/extra/x86_64/thunar/files/)
- [Manuel xdg-mime](https://man.archlinux.org/man/xdg-mime.1.en)
- [Manuel Pacman](https://man.archlinux.org/man/pacman.8)
- [Wiki MangoWM](https://github.com/mangowm/mango/wiki)
- [Documentation Noctalia](https://docs.noctalia.dev/noctalia/)
