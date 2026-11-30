#!/usr/bin/env bash
# Installation de paquets depuis les dépôts officiels utilisés par CachyOS.
# Aucun appel à l'AUR, aucun ajout de dépôt ni déploiement des Dotfiles.
set -euo pipefail

# --- Début du bilan intégré ---
# Affichage commun, sans fichier créé ni commande système exécutée.
# Les scripts appellent bilan_print APRES leur nettoyage/retour arrière existant.
# Les tableaux conservent seulement les événements confirmés dans le processus
# principal ; aucun bilan n'est imprimé depuis une substitution de commande.

# Le flux ordinaire varie selon le script ; les erreurs vont toujours sur stderr.
# Les libellés restent lisibles sans couleur (redirection, NO_COLOR, TERM=dumb).
bilan_couleurs() {
    GREEN='' YELLOW='' CYAN='' BLUE='' VIOLET='' BOLD='' RESET=''
    STATE_RED='' RED='' ERROR_RESET=''
    [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]] || return 0
    if [[ -t ${1:-1} ]]; then
        GREEN='\033[1;32m' YELLOW='\033[1;33m' CYAN='\033[1;36m'
        BLUE='\033[1;94m' VIOLET='\033[1;95m' BOLD='\033[1m' RESET='\033[0m'
        STATE_RED='\033[1;31m'
    fi
    if [[ -t 2 ]]; then RED='\033[1;31m' ERROR_RESET='\033[0m'; fi
}

bilan_init() {
    BILAN_TITRE=$1
    shift
    BILAN_ACTIF=true
    BILAN_IMPRIME=false
    BILAN_COMMENCE=false
    BILAN_CONFORME=false
    BILAN_ANNULE=false
    BILAN_SIMULATION=false
    BILAN_RETOUR_ARRIERE=false
    BILAN_ACTIONS=()
    BILAN_IGNORES=()
    BILAN_ERREURS=()
    BILAN_AVERTISSEMENTS=()
    BILAN_NOTES=()
    BILAN_TOTAUX=''
    local argument
    for argument in "$@"; do
        case "$argument" in
            --help|-h|--list) BILAN_ACTIF=false ;;
            --dry-run) BILAN_SIMULATION=true ;;
        esac
    done
    trap 'bilan_print "$?"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

# Marquer avant une action pouvant modifier la cible, puis confirmer seulement
# après les vérifications propres au script. Une sauvegarde seule n'est pas une
# preuve que l'opération demandée a réussi.
bilan_debut() { BILAN_COMMENCE=true; }
# Les appelants signalent la conformité après avoir vérifié l'état demandé.
bilan_conforme() { BILAN_CONFORME=true; }
bilan_action() { BILAN_ACTIONS+=("$*"); }
bilan_ignore() { BILAN_IGNORES+=("$*"); }
bilan_erreur() { BILAN_ERREURS+=("$*"); }
bilan_avertissement() { BILAN_AVERTISSEMENTS+=("$*"); }
bilan_note() { BILAN_NOTES+=("$*"); }
bilan_annule() { BILAN_ANNULE=true; bilan_ignore "$*"; }

bilan_liste() {
    local titre=$1 element affiche=0 limite=8
    shift
    (( $# > 0 )) || return 0
    printf '  %s : %s\n' "$titre" "$#" >&2
    # Les erreurs restent toutes visibles ; les longues listes d'actions ont
    # déjà leurs détails dans les étapes précédentes du terminal.
    if [[ "$titre" == 'Erreurs / avertissements' ]]; then limite=$#; fi
    for element in "$@"; do
        if (( affiche >= limite )); then
            printf '    … %s autres éléments ; voir les détails ci-dessus.\n' "$(( $# - affiche ))" >&2
            break
        fi
        printf '    - %s\n' "$element" >&2
        affiche=$((affiche + 1))
    done
}

bilan_chemins() {
    # Les variables sont celles des scripts appelants. Ne pas confondre un
    # instantané de travail temporaire avec une sauvegarde conservée.
    case "$BILAN_TITRE" in
        03*)
            if [[ -n ${BACKUP_FILE:-} && -f "$BACKUP_FILE" ]]; then
                printf '  Sauvegarde   : %s\n' "$BACKUP_FILE" >&2
                printf '  Retour arrière : sudo bash "%s" --restore "%s"\n' "$0" "$BACKUP_FILE" >&2
            fi
            ;;
        08*)
            if [[ -n ${backup:-} ]]; then printf '  Sauvegarde   : %s\n' "$backup" >&2; fi
            ;;
        *)
            local dossier=''
            case "$BILAN_TITRE" in
                02*|04*) dossier=${SESSION:-} ;;
                05*|06*|07*|09*|10*) dossier=${SNAPSHOT:-} ;;
                11*) dossier=${RUN_DIR:-} ;;
            esac
            if [[ -n "$dossier" ]]; then printf '  Suivi / sauvegardes : %s\n' "$dossier" >&2; fi
            ;;
    esac
    if [[ -n ${UNDO_FILE:-} ]]; then
        printf '  Retour arrière : examiner puis lancer sudo bash "%s"\n' "$UNDO_FILE" >&2
    fi
    if [[ -n ${UNDO:-} ]]; then
        printf '  Retour arrière : examiner puis lancer sudo bash "%s"\n' "$UNDO" >&2
    elif [[ "$BILAN_TITRE" == 02* && -n ${SESSION:-} && -f "$SESSION/restaurer.sh" ]]; then
        printf '  Retour arrière : examiner puis lancer sudo bash "%s/restaurer.sh"\n' "$SESSION" >&2
    elif [[ "$BILAN_TITRE" == 04* && -n ${SESSION:-} ]]; then
        printf '  Retour arrière : examiner puis lancer bash "%s/restaurer.sh"\n' "$SESSION" >&2
    fi
}

bilan_print() {
    local code=$1 resultat
    (( BASH_SUBSHELL == 0 )) || return 0
    $BILAN_IMPRIME && return 0
    BILAN_IMPRIME=true
    # Une erreur d'arguments reste visible, même si --list avait été demandé.
    if ! $BILAN_ACTIF && (( code == 0 )); then return 0; fi

    # Les scripts 09 et 11 simulent par défaut ; le 10 peut devenir un aperçu
    # lorsqu'il est lancé sans terminal. Lire le mode réellement retenu.
    case "$BILAN_TITRE" in
        09*) [[ ${APPLY:-false} == true ]] || BILAN_SIMULATION=true ;;
        10*) [[ ${MODE:-} != preview ]] || BILAN_SIMULATION=true ;;
        11*) [[ ${MODE:---dry-run} != --dry-run ]] || BILAN_SIMULATION=true ;;
    esac
    if $BILAN_ANNULE && [[ "$code" != 129 && "$code" != 130 && "$code" != 143 ]]; then
        resultat='Annulé'
        if $BILAN_COMMENCE; then resultat='Annulé après le début des opérations'; fi
    elif (( code != 0 )); then
        if (( ${#BILAN_ACTIONS[@]} > 0 )) && ! $BILAN_SIMULATION && ! $BILAN_RETOUR_ARRIERE; then
            resultat='Partiellement réussi'
        else
            resultat='Échoué'
        fi
        case "$code" in 129|130|143) resultat='Interrompu' ;; esac
    elif $BILAN_SIMULATION; then
        resultat='Simulation terminée'
    elif (( ${#BILAN_ERREURS[@]} + ${#BILAN_AVERTISSEMENTS[@]} > 0 )); then
        resultat='Terminé avec avertissements'
    elif $BILAN_CONFORME && ! $BILAN_COMMENCE && (( ${#BILAN_ACTIONS[@]} == 0 )); then
        resultat='Déjà conforme'
    else
        resultat='Réussi'
    fi

    printf '\n── Bilan de l’opération ──────────────────────────────\n' >&2
    printf '  Script       : %s\n  Résultat     : %s\n  Code de sortie : %s\n' "$BILAN_TITRE" "$resultat" "$code" >&2
    if [[ -n "$BILAN_TOTAUX" ]]; then printf '  Totaux       : %s\n' "$BILAN_TOTAUX" >&2; fi
    if (( code != 0 )) && [[ -n ${BILAN_ETAPE:-} ]]; then
        printf '  Dernière étape : %s\n' "$BILAN_ETAPE" >&2
    fi
    if $BILAN_SIMULATION; then
        printf '  Mode         : simulation ; aucune application effectuée.\n' >&2
    fi
    if $BILAN_RETOUR_ARRIERE; then
        bilan_liste 'Actions terminées avant le retour arrière' ${BILAN_ACTIONS[@]+"${BILAN_ACTIONS[@]}"}
    else
        bilan_liste 'Actions confirmées' ${BILAN_ACTIONS[@]+"${BILAN_ACTIONS[@]}"}
    fi
    if (( ${#BILAN_ACTIONS[@]} == 0 )); then
        printf '  Actions confirmées : aucune modification confirmée.\n' >&2
    fi
    bilan_liste 'Inchangés / ignorés' ${BILAN_IGNORES[@]+"${BILAN_IGNORES[@]}"}
    bilan_liste 'Avertissements à vérifier' ${BILAN_AVERTISSEMENTS[@]+"${BILAN_AVERTISSEMENTS[@]}"}
    bilan_liste 'Erreurs / avertissements' ${BILAN_ERREURS[@]+"${BILAN_ERREURS[@]}"}
    if (( code != 0 )); then
        if $BILAN_COMMENCE; then
            printf '  À vérifier   : des changements peuvent subsister ; examiner les détails ci-dessus avant de relancer.\n' >&2
        else
            printf '  À vérifier   : lire le premier diagnostic ci-dessus avant de relancer.\n' >&2
        fi
    fi
    bilan_liste 'Détails de la session' ${REPORT[@]+"${REPORT[@]}"}
    bilan_liste 'Vérifications restantes / remarques' ${BILAN_NOTES[@]+"${BILAN_NOTES[@]}"}
    bilan_chemins
    return 0
}

# Contrôles communs intégrés : aucune écriture avant une confirmation.
cachyos_require() {
    local line id=''
    [[ -r /etc/os-release ]] || { bilan_erreur '/etc/os-release illisible.'; return 1; }
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in ID=*) id="${line#ID=}" ;; esac
    done < /etc/os-release
    case "$id" in cachyos|\"cachyos\"|\'cachyos\') return 0 ;;
        *) bilan_erreur 'Application réservée à la machine CachyOS cible.'; return 1 ;;
    esac
}

depot_stable() {
    case "$1" in
        core|extra|multilib|cachyos|cachyos-v3|cachyos-v4|cachyos-znver4|\
        cachyos-core-v3|cachyos-extra-v3|cachyos-core-v4|cachyos-extra-v4|\
        cachyos-core-znver4|cachyos-extra-znver4) return 0 ;;
        *) return 1 ;;
    esac
}

verifier_depots_stables() {
    local repo has_cachyos=false
    CACHYOS_REPOS=$(pacman-conf --repo-list) || return 1
    [[ -n "$CACHYOS_REPOS" ]] || { bilan_erreur 'Aucun dépôt configuré.'; return 1; }
    while IFS= read -r repo; do
        depot_stable "$repo" || { bilan_erreur "Dépôt tiers ou de test refusé : $repo"; return 1; }
        case "$repo" in cachyos|cachyos-*) has_cachyos=true ;; esac
    done <<< "$CACHYOS_REPOS"
    $has_cachyos || { bilan_erreur 'Aucun dépôt CachyOS stable configuré.'; return 1; }
    CACHYOS_PACMAN_CONFIG=$(pacman-conf) || return 1
}

bilan_verrou() {
    [[ ${BILAN_VERROUILLE:-false} != true ]] || return 0
    local path="/var/tmp/cachyos-operation-${EUID}-${BILAN_TITRE%% *}.lock" previous
    command -v flock >/dev/null || { bilan_erreur 'flock est requis avant application.'; return 1; }
    [[ ! -L "$path" && ( ! -e "$path" || ( -f "$path" && -O "$path" ) ) ]] || {
        bilan_erreur "Verrou non sûr : $path"; return 1;
    }
    previous=$(umask)
    umask 077
    exec 8>>"$path" || { umask "$previous"; return 1; }
    umask "$previous"
    [[ ! -L "$path" && -f "$path" && -O "$path" ]] || { bilan_erreur "Verrou remplacé : $path"; return 1; }
    flock -n 8 || { bilan_erreur 'Une autre exécution de ce script est en cours.'; return 1; }
    BILAN_VERROUILLE=true
}
# --- Fin du bilan intégré ---
bilan_init "05 · Paquets natifs" "$@"
export LC_ALL=C

DRY_RUN=false
LIST_ONLY=false
SNAPSHOT=''
TRANSACTION_STARTED=false

# Intégration Wayland et gestionnaire de paquets : exemples conservés.

      # Intégration Wayland (notamment Niri)
      #qt5-wayland
      #qt6-wayland

# Utilitaires
GROUP_UTILITAIRES=(
      flameshot
      gnome-disk-utility
      gparted
      #openrgb
      qbittorrent
      transmission-qt
      #lshw
      #fwupd
      #timeshift
      #7zip
      stow

      # Thunar : réseau, miniatures, archives et supports amovibles
      thunar
      gvfs
      gvfs-smb
      tumbler
      ffmpegthumbnailer
      thunar-archive-plugin
      file-roller
      thunar-volman
      catfish
      samba
      thunar-shares-plugin

)

# Apparence MangoWM / Noctalia
GROUP_APPARENCE=(
      # Thème GTK3 et outil de réglage GTK, icônes, polices et curseur.
      nwg-look

      # Outils Qt ; la prise en charge KColorScheme de qt6ct est à vérifier.
      # Ne pas installer qt6ct et une variante qt6ct-kde concurrente ensemble.
      qt5ct
      breeze5

)

# Polices
GROUP_POLICES=(
      ttf-jetbrains-mono-nerd
      ttf-meslo-nerd
      ttf-firacode-nerd

)

# Paquets de langue
GROUP_LANGUES=(
      firefox-i18n-fr
      thunderbird-i18n-fr

)

# Sécurité
GROUP_SECURITE=(
      #keepassxc
      bitwarden
      proton-pass
      #proton-vpn-gtk-app
      #firewalld
      #firewall-config
      ufw
      gufw

)

# Navigateur internet et email
GROUP_INTERNET=(
      firefox
      thunderbird
      #vivaldi
      #vivaldi-ffmpeg-codecs
      #brave-bin
      brave-origin-bin
      #helium-browser-bin
      #zen-browser-bin
      floorp-bin
      #waterfox-bin

)

# Multimédia
GROUP_MULTIMEDIA=(
      strawberry
      #vlc
      mpv

)

# Communication
GROUP_COMMUNICATION=(
      #discord
      vesktop-bin
      tailscale

)

# Office et notes
GROUP_BUREAUTIQUE=(
      libreoffice-fresh
      libreoffice-fresh-fr
      obsidian

)

# Virtualisation
GROUP_VIRTUALISATION=(
      distrobox
      podman

)

# Terminal
GROUP_TERMINAUX=(
      kitty
      foot
      #ghostty

)

# Outils en ligne de commande
GROUP_OUTILS_TERMINAL=(
      fastfetch
      git
      curl
      wget
      starship

)

# Développement
GROUP_DEVELOPPEMENT=(
      micro
      code
      github-desktop
      meld
      zed
      #Helix
      #lazydocker
      #neovim

      # Package manager
      #yay

)

# AI
GROUP_IA=(
      openai-codex
      claude-desktop
      claude-code
      #opencode
      #opencode-desktop

)

# KDE Plasma
GROUP_KDE=(
      #merkuro
      #dolphin-plugins
      #isoimagewriter
      #yakuake
      #krusader
      #systemdgenie
      #print-manager

)

PACKAGE_GROUPS=(utilitaires apparence polices langues securite internet multimedia communication bureautique virtualisation terminaux terminal developpement ia kde)
ESSENTIAL_GROUPS=(polices terminaux terminal)
PACKAGES=()
append_group() {
  case "$1" in
    utilitaires) PACKAGES+=(${GROUP_UTILITAIRES[@]+"${GROUP_UTILITAIRES[@]}"}) ;;
    apparence) PACKAGES+=(${GROUP_APPARENCE[@]+"${GROUP_APPARENCE[@]}"}) ;;
    polices) PACKAGES+=(${GROUP_POLICES[@]+"${GROUP_POLICES[@]}"}) ;;
    langues) PACKAGES+=(${GROUP_LANGUES[@]+"${GROUP_LANGUES[@]}"}) ;;
    securite) PACKAGES+=(${GROUP_SECURITE[@]+"${GROUP_SECURITE[@]}"}) ;;
    internet) PACKAGES+=(${GROUP_INTERNET[@]+"${GROUP_INTERNET[@]}"}) ;;
    multimedia) PACKAGES+=(${GROUP_MULTIMEDIA[@]+"${GROUP_MULTIMEDIA[@]}"}) ;;
    communication) PACKAGES+=(${GROUP_COMMUNICATION[@]+"${GROUP_COMMUNICATION[@]}"}) ;;
    bureautique) PACKAGES+=(${GROUP_BUREAUTIQUE[@]+"${GROUP_BUREAUTIQUE[@]}"}) ;;
    virtualisation) PACKAGES+=(${GROUP_VIRTUALISATION[@]+"${GROUP_VIRTUALISATION[@]}"}) ;;
    terminaux) PACKAGES+=(${GROUP_TERMINAUX[@]+"${GROUP_TERMINAUX[@]}"}) ;;
    terminal) PACKAGES+=(${GROUP_OUTILS_TERMINAL[@]+"${GROUP_OUTILS_TERMINAL[@]}"}) ;;
    developpement) PACKAGES+=(${GROUP_DEVELOPPEMENT[@]+"${GROUP_DEVELOPPEMENT[@]}"}) ;;
    ia) PACKAGES+=(${GROUP_IA[@]+"${GROUP_IA[@]}"}) ;;
    kde) PACKAGES+=(${GROUP_KDE[@]+"${GROUP_KDE[@]}"}) ;;
    *) fatal "Groupe inconnu : $1. Voir les groupes dans --help." 2 ;;
  esac
}


# Présentation du plan et du bilan dans le terminal.
bilan_couleurs 1
info() { printf '  %s\n' "$*"; }
status_line() { printf '  %b[%s]%b %s\n' "$1" "$2" "$RESET" "$3"; }
warn() { status_line "$YELLOW" 'Attention' "$*"; }
error() { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$*" >&2; }
fatal() { error "$1"; exit "${2:-1}"; }
step() { BILAN_ETAPE="$*"; printf '\n%b── %s/%s  %s%b\n' "$CYAN" "$1" "$STEPS" "$2" "$RESET"; }

show_help() {
  cat <<'EOF'
Usage : bash "05 - package_install.sh" [--list | --dry-run] [--groups LISTE]

  --help, -h   Afficher cette aide, sans privilèges ni contrôle système.
  --groups LISTE Sélectionner des groupes séparés par des virgules.
  --list       Afficher le catalogue complet ou les groupes demandés.
  --dry-run    Vérifier les dépôts et afficher les cibles, sans écriture,
               téléchargement, sudo, mise à jour ni nettoyage.

Dans le terminal, choisir les essentiels, des groupes ou tout le catalogue.
Sans terminal, la simulation sans sélection examine les essentiels.
L'installation exige un terminal et une confirmation du plan qui inclut
la mise à jour complète du système.
Sudo est utilisé uniquement pour Pacman si nécessaire. Pacman conserve ses
propres confirmations (conflits, remplacements et transaction finale).

Sources autorisées : cachyos, variantes stables v3/v4/znver4 et les dépôts
Arch stables core/extra/multilib normalement utilisés par CachyOS.
Tout dépôt tiers ou de test activé bloque l'exécution, dépendances comprises.
Aucun dépôt n'est ajouté ou désactivé automatiquement.

Les contrôles utilisent les bases locales existantes. Une base absente ou
un paquet introuvable bloque le script ; aucune synchronisation isolée -Sy.
La transaction réelle -Syu actualise les bases et confirme les versions finales.

L'inventaire avant/après est conservé dans un dossier privé sous /var/tmp.
Ce n'est pas une sauvegarde système : pas de restauration automatique,
pas de suppression de paquets ni de nettoyage du cache.
EOF
  printf '\nGroupes essentiels : %s\n' "${ESSENTIAL_GROUPS[*]}"
  printf '\nGroupes disponibles :\n'
  printf '  %s\n' "${PACKAGE_GROUPS[@]}"
}

SELECTED_PACKAGE_GROUPS=''
while (( $# > 0 )); do
  case "$1" in
    --help|-h) show_help; exit 0 ;;
    --list) LIST_ONLY=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --groups)
      [[ -z "$SELECTED_PACKAGE_GROUPS" && $# -ge 2 && -n "$2" && "$2" != -* ]] || fatal 'Valeur --groups manquante ou répétée.' 2
      SELECTED_PACKAGE_GROUPS="$2"; shift 2 ;;
    *) fatal "Option inconnue : $1. Utiliser --help." 2 ;;
  esac
done
cancel_selection() {
  bilan_annule 'Sélection des paquets annulée.'
  exit 0
}

# La liste sans sélection reste le catalogue complet pour le diagnostic.
REQUESTED_PACKAGE_GROUPS=("${ESSENTIAL_GROUPS[@]}")
if [[ -z "$SELECTED_PACKAGE_GROUPS" ]]; then
  if $LIST_ONLY; then
    REQUESTED_PACKAGE_GROUPS=("${PACKAGE_GROUPS[@]}")
  elif [[ -t 0 && -t 1 ]]; then
    printf '%s\n' '1  Mes paquets essentiels' '2  Choisir des groupes' '3  Tout le catalogue'
    printf 'Sélection [Entrée = essentiels, q = quitter] : '
    IFS= read -r answer || cancel_selection
    case "$answer" in
      ''|1) ;;
      2)
        printf 'Groupes disponibles : %s\n' "${PACKAGE_GROUPS[*]}"
        printf 'Groupes séparés par des virgules [Entrée = annuler] : '
        IFS= read -r SELECTED_PACKAGE_GROUPS || cancel_selection
        case "$SELECTED_PACKAGE_GROUPS" in ''|q|Q) cancel_selection ;; esac
        ;;
      3) REQUESTED_PACKAGE_GROUPS=("${PACKAGE_GROUPS[@]}") ;;
      q|Q) cancel_selection ;;
      *) fatal 'Choisir 1, 2, 3 ou q.' 2 ;;
    esac
  fi
fi
if [[ -n "$SELECTED_PACKAGE_GROUPS" ]]; then
  [[ "$SELECTED_PACKAGE_GROUPS" != ,* && "$SELECTED_PACKAGE_GROUPS" != *, && "$SELECTED_PACKAGE_GROUPS" != *,,* ]] || fatal 'Liste de groupes mal formée.' 2
  IFS=, read -r -a REQUESTED_PACKAGE_GROUPS <<< "$SELECTED_PACKAGE_GROUPS"
fi
SEEN_PACKAGE_GROUPS=' '
for group in "${REQUESTED_PACKAGE_GROUPS[@]}"; do
  [[ "$SEEN_PACKAGE_GROUPS" != *" $group "* ]] || fatal "Groupe dupliqué : $group" 2
  append_group "$group"
  SEEN_PACKAGE_GROUPS+="$group "
done
if $LIST_ONLY; then
  if [[ -n ${PACKAGES[0]:-} ]]; then printf '%s\n' "${PACKAGES[@]}"; fi
  exit 0
fi
[[ -n ${PACKAGES[0]:-} ]] || fatal 'Aucun paquet actif dans les groupes sélectionnés.' 2

on_exit() {
  local status=$1
  if (( status != 0 )) && $TRANSACTION_STARTED; then
    bilan_note 'Pacman a pu effectuer des changements. Examiner son journal ; aucun retour arrière automatique.'
  fi
  bilan_print "$status"
}
trap 'on_exit $?' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

STEPS=4
printf '%bCachyOS · Paquets natifs%b\n' "$BOLD" "$RESET"
if $DRY_RUN; then
  STEPS=3
  status_line "$CYAN" 'Simulation' 'Aucun sudo nécessaire.'
else
  status_line "$BOLD" 'Privilèges' 'Lancer depuis le compte utilisateur. Le script utilise sudo pour la transaction Pacman après confirmation.'
fi
step 1 'Vérifier les prérequis'
[[ $(uname -s) == Linux ]] || fatal 'Ce script nécessite CachyOS Linux.'
[[ -r /etc/os-release ]] || fatal '/etc/os-release est introuvable.'
OS_ID=$(awk -F= '$1 == "ID" {gsub(/["\047]/, "", $2); print $2}' /etc/os-release)
[[ "$OS_ID" == cachyos ]] || fatal 'Ce script est réservé à CachyOS.'
for tool in pacman pacman-conf awk; do
  command -v "$tool" >/dev/null 2>&1 || fatal "Commande requise absente : $tool."
done

allowed_repository() {
  case "$1" in
    core|extra|multilib|cachyos|cachyos-v3|cachyos-v4|cachyos-znver4|\
    cachyos-core-v3|cachyos-extra-v3|cachyos-core-v4|cachyos-extra-v4|\
    cachyos-core-znver4|cachyos-extra-znver4) return 0 ;;
    *) return 1 ;;
  esac
}

check_repositories() {
  local repository configured has_cachyos=false
  configured=$(pacman-conf --repo-list) || fatal 'Lecture des dépôts impossible.'
  [[ -n "$configured" ]] || fatal 'Aucun dépôt configuré.'
  while IFS= read -r repository; do
    allowed_repository "$repository" || fatal "Dépôt non autorisé activé : $repository. Aucun changement effectué."
    case "$repository" in cachyos|cachyos-*) has_cachyos=true ;; esac
  done <<< "$configured"
  $has_cachyos || fatal 'Aucun dépôt CachyOS stable activé.'
  CONFIGURED_REPOS=$configured
  CONFIG_EFFECTIVE=$(pacman-conf) || fatal 'Lecture de la configuration effective impossible.'
}

resolve_packages() {
  local listing package target missing=0
  check_repositories
  # -Sl consulte les bases locales : aucun téléchargement ni rafraîchissement.
  listing=$(pacman -Sl) || fatal 'Bases locales indisponibles. Vérifier les dépôts sur la machine cible.'
  TARGETS=()
  info 'Paquets sélectionnés et dépôts (priorité de la configuration Pacman) :'
  for package in "${PACKAGES[@]}"; do
    # Respecter le premier dépôt trouvé dans l’ordre de priorité Pacman.
    target=$(awk -v pkg="$package" '$2 == pkg && !found {print $1 "/" $2; found=1}' <<< "$listing")
    if [[ -z "$target" ]]; then
      error "Paquet introuvable : $package. Vérifier son nom et les dépôts avec pacman -Si $package."
      missing=$((missing + 1))
      continue
    fi
    allowed_repository "${target%%/*}" || fatal "Source non autorisée : $target."
    TARGETS+=("$target")
    status_line "$CYAN" 'Sélectionné' "$target"
  done
  (( missing == 0 )) || fatal "$missing paquet(s) introuvable(s). Aucune installation ; aucun recours à l'AUR."
}

step 2 'Examiner les paquets et leurs dépôts'
info "Groupes sélectionnés : ${REQUESTED_PACKAGE_GROUPS[*]}"
resolve_packages
installed_names=$(pacman -Qq) || fatal 'Lecture des paquets installés impossible.'
present_count=0
for package in "${PACKAGES[@]}"; do
  if [[ $'\n'"$installed_names"$'\n' == *$'\n'"$package"$'\n'* ]]; then present_count=$((present_count + 1)); fi
done
info "Sélection : ${#PACKAGES[@]} paquets, $present_count déjà présents, $((${#PACKAGES[@]} - present_count)) manquants."
# La revalidation des dépôts reste nécessaire après confirmation.
warn 'La transaction met à jour tout le système et installe les paquets manquants.'
info 'Inventaire privé avant/après ; aucun nettoyage du cache.'
info 'Les Dotfiles, services, permissions utilisateur et réglages Niri ne sont pas configurés par ce script.'
info 'Les scripts et hooks propres aux paquets peuvent modifier le système pendant la transaction.'
printf 'Commande :'
printf ' %q' pacman -Syu --needed "${TARGETS[@]}"
printf '\n'
if $DRY_RUN; then
  step 3 'Limites de l’aperçu'
  info 'Disponibilité constatée dans les bases locales ; versions finales vérifiées par la transaction réelle.'
  exit 0
fi

step 3 'Confirmer et lancer la transaction Pacman'
[[ -t 0 && -t 1 ]] || fatal 'Exécution réelle refusée sans terminal interactif. Utiliser --dry-run pour examiner.'
SUDO=()
if [[ $EUID -ne 0 ]]; then
  command -v sudo >/dev/null 2>&1 || fatal 'sudo est nécessaire pour la transaction Pacman.'
  SUDO=(sudo)
fi
for tool in mktemp chmod; do
  command -v "$tool" >/dev/null 2>&1 || fatal "Commande requise absente : $tool."
done
warn 'Prévoir une sauvegarde ou un instantané pour un retour système complet.'
printf 'Autoriser la création de l’inventaire et la transaction décrite ? [o/N] '
IFS= read -r answer || fatal 'Confirmation non reçue.'
case "$answer" in
  o|O|oui|Oui|y|Y|yes) ;;
  *) bilan_annule 'Installation refusée avant la transaction.'; info 'Installation annulée ; aucun fichier écrit.'; exit 0 ;;
esac

# Revalider après l'attente de confirmation, avant toute écriture.
PREVIEW_REPOS=$CONFIGURED_REPOS
PREVIEW_CONFIG=$CONFIG_EFFECTIVE
PREVIEW_TARGETS=$(printf '%s\n' "${TARGETS[@]}")
resolve_packages
[[ "$PREVIEW_REPOS" == "$CONFIGURED_REPOS" && "$PREVIEW_CONFIG" == "$CONFIG_EFFECTIVE" && "$PREVIEW_TARGETS" == "$(printf '%s\n' "${TARGETS[@]}")" ]] ||
  fatal 'Les dépôts ou les cibles ont changé. Relancer pour examiner le nouvel aperçu.'

umask 077
SNAPSHOT=$(mktemp -d /var/tmp/cachyos-packages.XXXXXXXX) || fatal 'Création du dossier d’inventaire impossible.'
chmod 700 "$SNAPSHOT"
pacman -Q > "$SNAPSHOT/paquets-avant.txt"
pacman -Qqe > "$SNAPSHOT/explicites-avant.txt"
# Une sélection sans paquet étranger peut renvoyer 1. Distinguer ce résultat
# d'une erreur de lecture accompagnée d'un diagnostic.
query_status=0
pacman -Qqm > "$SNAPSHOT/etrangers-avant.txt" 2> "$SNAPSHOT/diagnostic-etrangers.txt" || query_status=$?
if (( query_status != 0 )); then
  (( query_status == 1 )) && [[ ! -s "$SNAPSHOT/etrangers-avant.txt" && ! -s "$SNAPSHOT/diagnostic-etrangers.txt" ]] ||
    fatal 'Lecture des paquets étrangers impossible.'
fi
printf '%s\n' "$CONFIG_EFFECTIVE" > "$SNAPSHOT/pacman-conf-avant.txt"
printf '%s\n' "${TARGETS[@]}" > "$SNAPSHOT/cibles.txt"
cat > "$SNAPSHOT/LIRE-MOI.txt" <<'EOF'
Inventaire de la transaction CachyOS, pas une sauvegarde système.
paquets-avant.txt : noms et versions avant la transaction.
explicites-avant.txt : paquets installés explicitement avant la transaction.
etrangers-avant.txt : paquets absents des bases synchronisées au moment du relevé.
cibles.txt : cibles explicites dépôt/paquet demandées.
paquets-apres.txt : état après la tentative, si la lecture a réussi.
pacman-conf-avant.txt : configuration effective lors du relevé.

Pour diagnostiquer : comparer les inventaires et consulter /var/log/pacman.log
(ou le LogFile personnalisé dans pacman-conf-avant.txt).
Aucune commande automatique de suppression ou de rétrogradation n'est générée.
Un retour à une ancienne version doit tenir compte des dépendances et nécessite
des archives compatibles ou un instantané système existant.
Les fichiers personnels, configurations et services ne sont pas sauvegardés ici.
EOF
status_line "$VIOLET" 'Inventaire' "$SNAPSHOT"
bilan_debut
TRANSACTION_STARTED=true
# Une transaction groupée, cibles attachées au dépôt, confirmations natives.
# Aucune synchronisation -Sy séparée susceptible de laisser une mise à jour partielle.
status=0
${SUDO[@]+"${SUDO[@]}"} pacman -Syu --needed "${TARGETS[@]}" || status=$?
step 4 'Vérifier la transaction'
pacman -Q > "$SNAPSHOT/paquets-apres.txt" || fatal 'Lecture de l’état final impossible ; vérifier le journal Pacman.'
(( status == 0 )) || fatal 'La transaction Pacman a échoué ou a été annulée. Aucun succès annoncé.' "$status"

missing=0
new_count=0
for package in "${PACKAGES[@]}"; do
  before_version=$(awk -v pkg="$package" '$1 == pkg {print $2; exit}' "$SNAPSHOT/paquets-avant.txt")
  after_version=$(awk -v pkg="$package" '$1 == pkg {print $2; exit}' "$SNAPSHOT/paquets-apres.txt")
  if [[ -z "$after_version" ]]; then
    error "Paquet demandé absent après la transaction : $package"
    missing=$((missing + 1))
    continue
  fi
  if [[ -z "$before_version" ]]; then new_count=$((new_count + 1)); fi
  if [[ -z "$after_version" ]]; then
    warn "$package présent, version absente de l’inventaire final."
  elif [[ -z "$before_version" ]]; then
    bilan_action "$package : installé ($after_version)."
    status_line "$GREEN" 'Installé' "$package · $after_version"
  elif [[ "$before_version" != "$after_version" ]]; then
    bilan_action "$package : $before_version → $after_version."
    status_line "$GREEN" 'Version changée' "$package · $before_version → $after_version"
  else
    bilan_ignore "$package : déjà à jour ($after_version)."
    status_line "$BLUE" 'Inchangé' "$package · $after_version"
  fi
done
(( missing == 0 )) || fatal "$missing paquet(s) demandé(s) absent(s) après la transaction."
BILAN_TOTAUX="${#PACKAGES[@]} paquets demandés présents, dont $new_count nouvellement installés."
bilan_note 'Les autres changements du système sont consignés par Pacman. Cache conservé.'
