# Installation des logiciels

[Accueil](../README.md) · [Utiliser les scripts](utilisation.md) · [Tous les guides](../README.md#choisir-un-script)

Le script `05 - package_install.sh` propose les paquets essentiels par défaut.
Le catalogue reste accessible par groupes ou en entier.
Après confirmation, le script installe la sélection dans une seule transaction
`pacman -Syu --needed dépôt/paquet…`.
Tealdeer et les autres modules du terminal sont proposés séparément par le
[script 04](zsh.md).

## Examiner puis exécuter

```bash
bash "05 - package_install.sh" --help
bash "05 - package_install.sh" --list
# Sur la machine CachyOS : contrôle en lecture seule.
bash "05 - package_install.sh" --dry-run
# Seulement lorsque l'installation est souhaitée :
bash "05 - package_install.sh"
```

L'aide et la liste fonctionnent sans Linux ni privilèges. La simulation nécessite
CachyOS, Pacman, pacman-conf et leurs bases existantes. Elle ne crée aucun fichier,
ne synchronise pas les bases, ne télécharge rien et n'appelle pas sudo.
Une base manquante ou un paquet introuvable est bloquant : le script n'effectue
jamais de synchronisation isolée `-Sy` pour contourner ce refus.

L'exécution réelle exige un terminal interactif et une réponse affirmative après
l'aperçu des cibles et des effets. Pacman conserve ses propres confirmations pour
les dépendances, conflits, remplacements et versions finales. Il peut notamment
proposer un remplacement du client tldr existant selon les paquets installés.
Aucune option `--yes` ou `--noconfirm` n'est prévue.

## Paquets déjà installés et intégration Flatpak

Avec `--needed`, un paquet déjà à jour n'est pas réinstallé. Une version plus
récente est installée pendant la mise à jour complète. `-Syu` met également à
jour les paquets du système qui ne font pas partie des cibles sélectionnées.

`distrobox` et `podman` font partie du groupe `virtualisation`. Le
[script Flatpak](flatpak-install.md) les propose aussi pour BoxBuddy lorsqu’ils
manquent, ainsi que Flatpak. Le [script QEMU](qemu.md) complète les paquets
de virtualisation et configure libvirt si tu veux utiliser Virt-Manager.

## Choisir les groupes

Dans le menu, Entrée choisit les essentiels, soit les groupes de polices,
de terminaux et d’utilitaires du terminal. Les autres choix permettent de
saisir des groupes ou de prendre le catalogue complet. `q` quitte le menu.

`--help` affiche les groupes disponibles et ceux du profil essentiel.
`--list` affiche le catalogue complet tel qu’il est défini dans le script.
Combiner `--groups` avec `--list` pour afficher les paquets choisis ou avec
`--dry-run` pour examiner le plan. Sans terminal ni groupe explicite,
`--dry-run` examine les essentiels.

```bash
bash "05 - package_install.sh" --groups virtualisation,terminal --list
bash "05 - package_install.sh" --groups virtualisation,terminal --dry-run
```

Après autorisation de l'installation sur la cible, retirer `--dry-run`. Même avec
un seul groupe, la transaction `-Syu` met à jour tout le système. Aucun groupe ne
configure les services ou les applications. La sélection de `langues` ne force
pas le groupe `internet` ; Pacman décide des dépendances réelles.

Le bilan affiche combien de paquets demandés sont présents et combien viennent
d’être installés. En cas de refus ou d’échec, regarder le premier diagnostic
et l’emplacement de l’inventaire s’il a été créé. Un dépôt tiers actif,
dont [master-archrepo](master-archrepo.md), arrête le contrôle de provenance.

## Apparence avec MangoWM et Noctalia

Le groupe `apparence` fournit `adw-gtk-theme`, `nwg-look`, `qt5ct`, `qt6ct`,
`breeze`, `breeze5`, `breeze-icons` et `capitaine-cursors`. Il est proposé dans
le catalogue complet et dans la sélection de groupes, sans modifier les essentiels.
Il installe les outils et thèmes ; il ne les applique pas.

```bash
bash "05 - package_install.sh" --groups apparence --list
# Sur CachyOS : vérifier les dépôts et les cibles sans installation.
bash "05 - package_install.sh" --groups apparence --dry-run
```

Pour harmoniser ensuite la session CachyOS, sauvegarder les configurations
actives GTK, Qt5ct, Qt6ct, MangoWM, Noctalia et `kdeglobals`, ainsi que les valeurs
GSettings des thèmes, icônes et curseurs. Vérifier les liens symboliques avant
toute modification : les outils graphiques peuvent écrire dans le dépôt lié.

1. Dans **Noctalia → Paramètres → Templates**, conserver **GTK3**, **GTK4**,
   **Qt** et **KColorScheme** activés pour générer les palettes.
2. Dans **nwg-look**, choisir **adw-gtk3**, les icônes **Breeze** et le curseur
   **capitaine-cursors**, taille **24**. Décocher son option **GTK4** pour laisser
   Noctalia gérer les couleurs GTK4. Appliquer, puis régénérer les modèles Noctalia.
3. Dans **qt6ct**, choisir le style **Breeze**, les icônes **breeze** et la palette
   **noctalia (KColorScheme)** pour Dolphin. Si elle est absente, vérifier les
   capacités du paquet installé avant tout remplacement : le script ne choisit
   pas automatiquement une variante `qt6ct-kde`. Voir le
   [guide Dolphin/KColorScheme](noctalia-kcolorscheme.md).
4. Dans **qt5ct**, choisir également **Breeze**, les icônes **breeze** et la palette
   **noctalia**. Vérifier que les applications Qt5 chargent bien le plugin Qt5ct ;
   le fichier de réglages seul ne suffit pas. Un avertissement de variable
   d’environnement demande un diagnostic de la version installée, pas l’ajout
   de deux valeurs globales contradictoires.
5. Pour utiliser les mêmes icônes partout, aligner aussi `[Icons] Theme` de
   `~/.config/kdeglobals` sur `breeze` : le dépôt contient actuellement
   `breeze-dark`. Conserver **capitaine-cursors / 24** dans MangoWM et GTK.
   Si le curseur diffère dans Qt/XWayland, vérifier les variables de session
   `XCURSOR_THEME` et `XCURSOR_SIZE` avant de les harmoniser.
6. Fermer et rouvrir les applications ; rouvrir la session si des variables
   d’environnement ont changé. Contrôler Thunar, Dolphin et une application Qt5,
   puis vérifier qu’un changement de palette Noctalia est bien suivi.

Le retour arrière consiste à restaurer les fichiers et valeurs GSettings
sauvegardés, puis à rouvrir la session. Aucun de ces réglages n’est appliqué
par le script. Le rendu réel et les paquets présents restent à vérifier sur la cible.

Références : [GTK/Qt et modèles Noctalia](https://docs.noctalia.dev/noctalia/templates/official/gtk-qt/)
et [catalogue CachyOS](https://packages.cachyos.org/).

## Provenance et contrôle sur la cible

Le script vérifie les bases locales et les dépôts configurés avant toute
installation. Aucun recours automatique à l'AUR ni téléchargement externe.
Consulter le [catalogue CachyOS](https://packages.cachyos.org/) pour la disponibilité
courante.
Une entrée absente reste bloquante, sans substitution silencieuse.
Un groupe entièrement commenté produit une liste vide avec `--list` ; son
installation seule est refusée avant toute commande système.

### Relevé historique du 12 novembre 2026

Le tableau suivant conserve les liens du précédent relevé documentaire. Il porte
sur l'ancienne sélection de 47 paquets et ne décrit pas le catalogue actuel :
notamment `brave-bin` a été remplacé par `brave-origin-bin` dans la sélection.
Les dépôts indiqués sont ceux de ce relevé, pas une garantie de provenance actuelle.

<details>
<summary>Anciennes références de provenance</summary>

| Paquet | Dépôt constaté | Fiche consultée |
| --- | --- | --- |
| `qt6-wayland` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/qt6-wayland) |
| `catfish` | `extra` | [Arch officiel — catalogue CachyOS inaccessible](https://archlinux.org/packages/extra/any/catfish/) |
| `flameshot` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/flameshot) |
| `gnome-disk-utility` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/gnome-disk-utility) |
| `gparted` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/gparted) |
| `openrgb` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/openrgb) |
| `qbittorrent` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/qbittorrent) |
| `transmission-qt` | `extra` | [Arch officiel — catalogue CachyOS inaccessible](https://archlinux.org/packages/extra/x86_64/transmission-qt/) |
| `lshw` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/lshw) |
| `fwupd` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/fwupd) |
| `7zip` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/7zip) |
| `ttf-jetbrains-mono-nerd` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/ttf-jetbrains-mono-nerd) |
| `ttf-meslo-nerd` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/ttf-meslo-nerd) |
| `ttf-firacode-nerd` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/ttf-firacode-nerd) |
| `firefox-i18n-fr` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/firefox-i18n-fr) |
| `thunderbird-i18n-fr` | `cachyos-extra-v3` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos-extra-v3/x86_64_v3/thunderbird-i18n-fr) |
| `bitwarden` | `extra` | [Arch officiel — catalogue CachyOS inaccessible](https://archlinux.org/packages/extra/x86_64/bitwarden/) |
| `firefox` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/firefox) |
| `thunderbird` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/thunderbird) |
| `brave-bin` | `cachyos` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos/x86_64/brave-bin) |
| `strawberry` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/strawberry) |
| `mpv` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/mpv) |
| `vesktop-bin` | `cachyos` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos/x86_64/vesktop-bin) |
| `libreoffice-fresh` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/libreoffice-fresh) |
| `libreoffice-fresh-fr` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/libreoffice-fresh-fr) |
| `obsidian` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/obsidian) |
| `qemu-full` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/qemu-full) |
| `swtpm` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/swtpm) |
| `virt-manager` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/virt-manager) |
| `distrobox` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/any/distrobox) |
| `podman` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/podman) |
| `kitty` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/kitty) |
| `foot` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/foot) |
| `ghostty` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/ghostty) |
| `fastfetch` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/fastfetch) |
| `tealdeer` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/tealdeer) |
| `git` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/git) |
| `curl` | `core` | [Catalogue CachyOS](https://packages.cachyos.org/package/core/x86_64/curl) |
| `wget` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/wget) |
| `micro` | `cachyos-extra-v4` | [Catalogue CachyOS](https://dashboard.cachyos.org/package/cachyos-extra-v4/x86_64_v4/micro) |
| `code` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/code) |
| `github-desktop` | `cachyos` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos/x86_64/github-desktop) |
| `meld` | `extra` | [Catalogue CachyOS](https://dashboard.cachyos.org/package/extra/any/meld) |
| `zed` | `extra` | [Catalogue CachyOS](https://packages.cachyos.org/package/extra/x86_64/zed) |
| `openai-codex` | `cachyos-extra-v3` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos-extra-v3/x86_64_v3/openai-codex) |
| `claude-desktop` | `cachyos` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos/x86_64/claude-desktop) |
| `claude-code` | `cachyos` | [Catalogue CachyOS](https://packages.cachyos.org/package/cachyos/x86_64/claude-code) |

</details>

## Inventaires et limites du retour arrière

Après accord, un dossier privé de mode `0700` est créé sous
`/var/tmp/cachyos-packages.XXXXXXXX`. Il contient les noms et versions avant/après,
les paquets explicites, les paquets étrangers, les cibles et la configuration
Pacman effective. Si lancé entièrement avec sudo, ce dossier appartient à root.
Il peut contenir des URL de miroirs privées : ne pas le publier sans examen.

L'inventaire n'est pas une sauvegarde des fichiers ni un instantané système.
Il n'annule ni une mise à jour, ni les effets des hooks. Prévoir une sauvegarde
ou un instantané si un retour système complet est nécessaire. Aucun faux script
de récupération, nettoyage du cache, désinstallation ou rétrogradation
automatique n'est généré. Les archives existantes restent disponibles.

Le script ne déploie pas les Dotfiles, ne change pas le shell et ne configure
ni Niri, ni la virtualisation, ni les services. Ces intégrations restent du
ressort de leurs scripts dédiés. Les applications peuvent nécessiter des étapes
supplémentaires avant leur utilisation.

Toute transaction en erreur conserve un code non nul et les inventaires disponibles.
La présence de tous les paquets sélectionnés est contrôlée après succès de Pacman. Le compteur final
concerne les paquets demandés nouvellement installés, hors dépendances ; les autres
changements sont détaillés dans les inventaires et le journal Pacman.

## Validation

```bash
bash -n "05 - package_install.sh"
python3 -B -m unittest discover -s tests -p test_package_install.py -v
```

Les tests utilisent de faux Pacman, sudo et des inventaires dans une fixture
privée. Ils couvrent notamment les confirmations par pseudo-terminal, les refus
de dépôts tiers, les paquets absents, la simulation sans écriture et les échecs.
Ils ne téléchargent ni n'installent rien. Aucune transaction native sous CachyOS
n'a été exécutée dans le cadre de la préparation de ces changements.

Le contrôle statique vérifie que le catalogue correspond aux listes des groupes
affichés par le script et qu'il ne contient pas de doublons. Les tests simulés
vérifient aussi les erreurs de sélection et les cibles de la transaction.
