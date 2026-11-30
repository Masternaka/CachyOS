# Utiliser les scripts

[Accueil](../README.md) · [Choisir un script](../README.md#choisir-un-script) ·
[Diagnostic et validation](validation.md)

Toutes les commandes partent de la racine du dépôt, depuis le compte concerné
sur CachyOS. Dans Fish, Bash ou Zsh, conserver `bash` et les guillemets autour
du nom du fichier. Les exemples d'application ci-dessous changent réellement
la machine : les utiliser seulement une fois le plan examiné et l'action voulue.
Les scripts 01 à 12 contiennent leur code et ne chargent aucun auxiliaire du
dossier `scripts/`. Les scripts 04, 07 et 12 conservent du Python intégré :
Python 3 doit être disponible. Le script 04 nécessite aussi les configurations
`Dotfiles/` à côté de lui ; avec Stow, conserver ce dossier à un chemin stable.

## Commandes à retenir

Ouvrir le terminal à la racine du dépôt et lancer le script voulu. Les menus
du pare-feu, de Zsh, de Flatpak et des disques s’ouvrent directement. Ajouter
`--dry-run` pour examiner les choix avant d’appliquer. Par exemple :

```bash
bash "04 - install_zsh.sh" --dry-run
bash "04 - install_zsh.sh"
```

Les commandes d’application qui demandent `sudo` sont indiquées ci-dessous.
La purge et l’installation AUR ont une option explicite pour passer de
l’aperçu à l’application.

| Mode | Usage |
| --- | --- |
| `--help` | Afficher l'aide du script ; aucun lancement réel. |
| `--list` | Consulter un catalogue, uniquement sur les scripts 05, 06, 09 et 11. Sur le script 09, c'est l'état local des applications. |
| `--dry-run` | Lire l'état disponible et présenter le plan, sur les douze scripts. N'installe pas les outils manquants. |
| Application | Dépend du script : retrait de `--dry-run`, `--apply` ou `--install`. Voir chaque exemple ci-dessous. |

Un aperçu ne réserve pas l'état du système et ne garantit pas la réussite de
l'application. Certains contrôles nécessitent déjà Pacman, systemd ou d'autres
outils. Ne pas remplacer un refus par l'ajout de `sudo` ou d'une option forcée.
Les aides et listes des scripts 05, 06 et 11 peuvent se consulter hors CachyOS.

## Lire le bilan final

Les douze scripts affichent un bloc **Bilan de l’opération** à la fin d'une
opération ou d'une simulation. Il reprend le résultat, le code de sortie, les
actions confirmées, les éléments inchangés ou ignorés, les erreurs et les chemins
de suivi disponibles. Les vérifications restant à faire sont indiquées lorsque
le script peut les identifier.

```text
── Bilan de l’opération ──────────────────────────────
  Script       : 11 · Paquets AUR
  Résultat     : Partiellement réussi
  Code de sortie : 1
  Actions confirmées : 2
    - paquet A : présence finale vérifiée.
    - paquet B : présence finale vérifiée.
  Erreurs / avertissements : 1
    - Échec ou refus pour le paquet C ; arrêt du lot.
  À vérifier   : des changements peuvent subsister ; examiner les détails ci-dessus avant de relancer.
  Suivi / sauvegardes : /chemin/du/dossier
```

Les résultats distinguent **réussi**, **déjà conforme**, **partiellement réussi**, **annulé**,
**échoué**, **interrompu**, **simulation terminée** et, si nécessaire,
**terminé avec avertissements**. Une annulation peut survenir après certaines
actions ; celles-ci restent mentionnées. Une action dont seule la tentative
est connue n'est pas comptée comme réussie. « Aucune modification confirmée »
ne signifie donc pas qu'aucun changement n'a pu avoir lieu après un échec.

**Déjà conforme** indique que l'état demandé a été vérifié et qu'aucune
modification de la cible n'était nécessaire. Ce résultat concerne les services
systemd (01), les règles firewalld (02) et la configuration Pacman (03).

Les longues listes affichent leur total et leurs huit premiers éléments ; les
autres détails sont dans les étapes précédentes du terminal. Les erreurs ne
sont pas abrégées. Après le retour arrière automatique du mode règles du
pare-feu, les actions exécutées auparavant sont identifiées comme telles,
sans être présentées comme des changements encore appliqués.

Quand le script compte les applications, les paquets ou les volumes, la ligne
**Totaux** figure dans le même bilan. Le bilan s'affiche après le nettoyage ou la tentative de retour arrière prévue
par chaque script. Il ne crée aucun rapport supplémentaire sur disque et ne
change pas les codes de sortie existants. Les sauvegardes et inventaires propres
aux scripts sont conservés comme auparavant. Leurs chemins ne sont affichés que
lorsqu'ils sont connus ; un inventaire ne remplace pas une sauvegarde complète.

Le bilan utilise la sortie d'erreur (`stderr`) pour préserver les listes et les
aperçus de configuration sur la sortie standard. Les aides et les listes seules
ne reçoivent pas de bilan supplémentaire lorsqu'elles réussissent. Une erreur précoce
affiche les informations disponibles ; `SIGKILL`, une coupure de courant ou une
impossibilité d'écrire dans le terminal ne permettent pas de garantir un bilan.

## 01 · Services systemd

Préparer `bluez`, `util-linux` et `pacman-contrib`. Ajouter `openssh` si
le serveur SSH doit faire partie du plan.

```bash
# Aperçu sans sudo.
bash "01 - systemd_services.sh" --dry-run
```

Application volontaire :

```bash
sudo bash "01 - systemd_services.sh"
```

Entrée au choix SSH conserve son état actuel. Le script affiche ensuite
les actions prévues pour Bluetooth, les timers et SSH s’il est sélectionné.
Confirmer le plan pour l’appliquer. Les timers peuvent agir dès leur activation.
Le script affiche le chemin du fichier de retour arrière lorsqu’il en crée un.
[Détails et contrôles après application](systemd-services.md).

## 02 · Pare-feu

Depuis un accès local, choisir entre le menu UFW/firewalld et les règles d'un
firewalld déjà installé et actif :

```bash
bash "02 - firewalld_settings.sh" --dry-run
bash "02 - firewalld_settings.sh" --dry-run --zone home --services ssh,samba
```

Pour appliquer **un seul de ces plans**, reprendre la commande choisie sans
`--dry-run` et avec `sudo bash`. Une confirmation précède les modifications.
L'arrêt d'un pare-feu peut laisser la machine sans protection ; les ouvertures
SSH/Samba concernent toute la zone. Le script ne démarre pas ces serveurs.
Conserver le dossier de sauvegarde et examiner `restaurer.sh` avant usage.
[Guide pare-feu et migration depuis UFW](firewalld.md).

## 03 · Téléchargements parallèles Pacman

```bash
bash "03 - pacman_settings.sh" --dry-run --value 5
# Autre choix : estimation à partir du CPU et de la RAM.
bash "03 - pacman_settings.sh" --dry-run --auto
```

Application de la valeur examinée :

```bash
sudo bash "03 - pacman_settings.sh" --value 5
```

La valeur explicite est présentée puis confirmée avant toute écriture. Le script modifie
`/etc/pacman.conf`, conserve une sauvegarde et affiche son chemin. Les valeurs
vont de 0 à 20 ; `0` désactive la directive locale et exige une valeur effective
de 1. [Valeurs, contrôles et restauration](pacman-settings.md).

## 04 · Zsh et outils du terminal

Lancer depuis le compte utilisateur normal. Choisir les modules, le mode copie
ou Stow, les alias et la palette Starship dans le menu :

```bash
bash "04 - install_zsh.sh" --dry-run
# Exemple de sélection précise :
bash "04 - install_zsh.sh" --dry-run --mode stow --only zsh,starship,kitty,foot
```

Pour appliquer, relancer le menu ou la sélection voulue sans `--dry-run`.
Des accords distincts couvrent les paquets et la mise à jour système, fzf-tab
éventuel, le déploiement sauvegardé, le cache Tealdeer et le changement facultatif
du shell. Garder Fish comme shell reste possible. Ghostty et Fastfetch ne sont
pas des modules de cet installateur. [Options et restauration](zsh.md).

## 05 · Paquets natifs

```bash
bash "05 - package_install.sh" --help
bash "05 - package_install.sh" --list
bash "05 - package_install.sh" --groups virtualisation,terminal --dry-run
```

Après examen, appliquer cette sélection depuis le compte normal :

```bash
bash "05 - package_install.sh" --groups virtualisation,terminal
```

Sans `--groups`, le menu propose les essentiels, le choix des groupes
ou le catalogue complet. Entrée sélectionne les essentiels (polices Nerd
Fonts, Kitty et outils du terminal). **Même avec un seul groupe, Pacman met à jour
l'ensemble du système** après confirmation. Les dépôts tiers
et de test sont refusés. Une base locale absente ou ancienne peut empêcher
l'aperçu ; préparer séparément la mise à jour, sans `pacman -Sy` isolé.
Les inventaires avant/après ne constituent pas une sauvegarde complète.
[Choisir et consulter les groupes](package-install.md#choisir-les-groupes).

## 06 · Applications Flatpak

Dans la session du compte concerné, de préférence sous Niri :

```bash
bash "06 - flatpak_install.sh" --list
bash "06 - flatpak_install.sh" --dry-run --only 2,3
```

Pour ouvrir le menu d'installation, lancer sans `--dry-run` et sans `sudo` :

```bash
bash "06 - flatpak_install.sh"
```

Saisir les numéros séparés par des virgules ; Entrée sélectionne tout et `q`
annule. `--only` accepte aussi des identifiants exacts. Un accord couvre le plan,
y compris l'ajout éventuel de Flathub et les dépendances. Les commandes suivantes
utilisent des réponses automatiques ; les prérequis natifs manquants impliquent
une mise à jour complète avec Pacman. Relire le plan avant de confirmer.
[Catalogue, portée de l'accord et retour arrière](flatpak-install.md).

## 07 · QEMU et Virt-Manager

```bash
bash "07 - install_qemu.sh" --dry-run
# Si le réseau NAT ne doit pas être préparé :
bash "07 - install_qemu.sh" --dry-run --no-network
```

Lancer la commande choisie sans `--dry-run`, toujours depuis le compte normal,
pour appliquer après confirmations. Le script peut installer des paquets,
démarrer libvirt, préparer le stockage et le réseau NAT `192.168.122.0/24`.
Vérifier l'absence de conflit avec le LAN ou un VPN. Une permission locale
facultative permet d'administrer libvirt sans mot de passe ; elle demande un
accord séparé. [Prérequis KVM, sauvegardes et vérification d'une VM](qemu.md).

## 08 · Dépôt master-archrepo

Commencer par l’aide et l’aperçu local avec une empreinte vérifiée :

```bash
bash "08 - install-master-archrepo.sh" --help
bash "08 - install-master-archrepo.sh" --dry-run EMPREINTE_VERIFIEE
```

Pour ajouter volontairement le dépôt, obtenir l’empreinte primaire complète par
un canal de confiance distinct, puis remplacer le texte d’exemple :

```bash
sudo bash "08 - install-master-archrepo.sh" --apply EMPREINTE_VERIFIEE
```

La saisie d’`APPLIQUER` précède les écritures et téléchargements. La sauvegarde
privée conserve la configuration et le trousseau avant import, ainsi que les
instructions de récupération. L’installation des applications reste séparée.
[Vérifier l’empreinte et comprendre le retrait](master-archrepo.md).

## 09 · Désinstaller des applications

```bash
bash "09 - purge_applications.sh" --list
# Menu de sélection en simulation, sans suppression :
bash "09 - purge_applications.sh"
# Exemple ciblé :
bash "09 - purge_applications.sh" --dry-run --pacman haruna --config haruna
```

Pour appliquer, reprendre les cibles avec `--apply` à la place de `--dry-run`,
ou lancer `--apply` seul pour refaire la sélection. Le script exige la saisie
de `PURGER`, sauvegarde les éléments prévus puis désinstalle les applications
et met de côté les configurations ciblées. Fermer les applications avant cela.
Les données et caches restent hors de cette purge.
[Sélection des paquets Pacman, sauvegardes et réinstallation](purge-applications.md).

## 10 · Quatre disques secondaires

**Ce script contient les UUID des disques personnels et vise le compte
`gabriel`.** Vérifier ces valeurs dans le guide et le fichier avant usage.

```bash
bash "10 - disk_setup.sh" --dry-run
```

Pour poursuivre volontairement, lancer sans option depuis le compte normal.
Le menu propose sudo, puis des choix séparés pour les labels, les montages et
les propriétaires, tous refusés par défaut. `APPLIQUER` confirme les opérations
sélectionnées. Les volumes doivent être démontés et les données sauvegardées.
Le changement récursif de propriétaire est facultatif.
Le relevé des métadonnées ne remplace pas une sauvegarde des volumes.
[UUID, effets et retour arrière](disk-setup.md).

## 11 · Quatre paquets AUR

```bash
bash "11 - aur_install.sh" --list
bash "11 - aur_install.sh" --dry-run
```

Paru et ses prérequis doivent déjà être installés. Préparer séparément la mise
à jour complète et une sauvegarde restaurable, puis, si l'installation est voulue :

```bash
bash "11 - aur_install.sh" --install
```

Le script demande confirmation avant les téléchargements, vérifie les quatre
noms auprès de l'AUR, puis demande d'examiner chaque paquet avec la revue Paru.
Lire aussi les recettes des dépendances. Une installation interrompue peut
laisser des paquets présents ; une revue ne garantit pas leur sécurité.
[Contrôles AUR, suivi et retour arrière](aur-install.md).

## 12 · Thunar par défaut, Dolphin conservé

Depuis la session MangoWM du compte concerné, examiner le plan sans écriture :

```bash
bash "12 - thunar_default.sh" --dry-run
```

Pour appliquer après examen, utiliser `--apply`. Le script demande `INSTALLER`
si des paquets manquent, puis `CONFIGURER` pour les réglages. L’installation
éventuelle utilise sudo et une mise à jour complète Pacman. Sans paquet manquant,
seules les configurations personnelles sont adaptées, sans sudo.

Dolphin et `cachyos-mango-noctalia` restent installés. Les fichiers concernés
sont sauvegardés ; avec Stow, leurs cibles réelles sont adaptées sans remplacer
les liens. Recharger MangoWM et vérifier ensuite l’ouverture des dossiers.
[Prérequis, effets, sauvegardes et retour arrière](thunar-default.md).
