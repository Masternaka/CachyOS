#!/usr/bin/env bash
# Purge ciblée des paquets et des configurations du compte courant.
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
bilan_init "09 · Purge des applications" "$@"
export LC_ALL=C

APPLY=false
EXPLICIT_DRY_RUN=false
LIST=false
CATALOGUE_MODE=false
NATIVE=()
CONFIGS=()
SNAPSHOT=''

# Paquets natifs : nom Pacman, puis chemin facultatif sous XDG_CONFIG_HOME.
NATIVE_CATALOGUE=(
    'haruna:haruna'
)

bilan_couleurs 1
step() { BILAN_ETAPE="$*"; printf '\n%b── %s%b\n' "$CYAN" "$1" "$RESET"; }
info() { printf '  %s\n' "$*"; }
status_line() { printf '  %b[%s]%b %s\n' "$1" "$2" "$RESET" "$3"; }
warn() { status_line "$YELLOW" 'Attention' "$*"; }
fatal() { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$*" >&2; exit 1; }
show_command() { printf ' '; printf ' %q' "$@"; printf '\n'; }
show_help() {
    cat <<'HELP'
Usage : bash "09 - purge_applications.sh" [--dry-run | --apply] [cibles]

  --pacman NOM       Paquet natif installé, nom exact (option répétable).
  --config CHEMIN    Chemin relatif à XDG_CONFIG_HOME (~/.config par défaut).
  --list             Affiche l’état du catalogue sans demander de sélection.
  --dry-run          Affiche le plan sans sudo ni écriture (mode par défaut).
  --apply            Présente le plan puis demande confirmation.
  --help, -h         Affiche cette aide.

Sans cible en argument, choisir dans un seul menu avec les numéros ou les noms.
« tout » sélectionne toutes les entrées installées et admissibles du catalogue.
Lancer sans sudo. Avec --apply, le script utilise sudo pour les paquets natifs.
Une purge native archive d’abord les fichiers /etc déclarés par les paquets.
Les configurations personnelles sont mises de côté après la désinstallation.
HELP
}

relative_path() {
    case "/$1/" in
        *'//'*|*'/./'*|*'/../'*|*$'\n'*|*$'\r'*|*$'\t'*) return 1 ;;
    esac
}

while (( $# > 0 )); do
    case "$1" in
        --help|-h) show_help; exit 0 ;;
        --dry-run) EXPLICIT_DRY_RUN=true; shift ;;
        --apply) APPLY=true; shift ;;
        --list) LIST=true; shift ;;
        --pacman|--config)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != -* ]] || fatal "Valeur manquante : $1."
            case "$1" in
                --pacman)
                    [[ "$2" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.+@-]*$ ]] || fatal "Nom de paquet invalide : $2."
                    NATIVE+=("$2") ;;
                --config)
                    relative_path "$2" || fatal "Chemin de configuration invalide : $2."
                    CONFIGS+=("$2") ;;
            esac
            shift 2 ;;
        *) fatal "Option inconnue : $1. Utiliser --help." ;;
    esac
done
if $APPLY && $EXPLICIT_DRY_RUN; then fatal 'Choisir --apply ou --dry-run.'; fi
if (( ${#NATIVE[@]} + ${#CONFIGS[@]} == 0 )); then CATALOGUE_MODE=true; fi
if $LIST && { $APPLY || ! $CATALOGUE_MODE; }; then
    fatal 'Utiliser --list sans cible ni --apply.'
fi
if $APPLY; then
    status_line "$CYAN" 'Privilèges' 'Lancer sans sudo. Le script utilise sudo seulement pour retirer des paquets natifs.'
elif ! $LIST; then
    status_line "$CYAN" 'Simulation' 'Aucun sudo nécessaire.'
fi
[[ "$(uname -s)" == Linux ]] || fatal 'Lancer sur la machine CachyOS.'
[[ $EUID -ne 0 ]] || fatal 'Lancer avec le compte concerné, sans sudo.'
cachyos_require || exit 1
[[ -n "${HOME:-}" && "$HOME" == /* && -d "$HOME" && "$HOME" != / && ! -L "$HOME" ]] ||
    fatal 'Dossier personnel non pris en charge.'
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
check_config_home() {
    [[ "$CONFIG_HOME" == "$HOME/"* ]] && relative_path "${CONFIG_HOME#"$HOME/"}" ||
        fatal 'XDG_CONFIG_HOME doit être un chemin normalisé sous HOME.'
}

contains_line() { [[ $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]; }
show_catalogue() {
    local installed entry label i number
    local pacman_readable=false
    NATIVE_AVAILABLE=()
    CATALOGUE_NAMES=()
    if command -v pacman >/dev/null && installed=$(pacman -Qq); then
        pacman_readable=true
    fi
    step 'Catalogue · Paquets natifs (Pacman)'
    for i in "${!NATIVE_CATALOGUE[@]}"; do
        entry="${NATIVE_CATALOGUE[i]%%:*}"
        number=$((i + 1))
        CATALOGUE_NAMES[number]="$entry"
        label="$number. $entry"
        if ! $pacman_readable; then
            status_line "$YELLOW" 'État inconnu' "$label"
        elif contains_line "$installed" "$entry"; then
            status_line "$GREEN" 'Installé' "$label"
            NATIVE_AVAILABLE+=("$number")
        else
            status_line "$BLUE" 'Absent' "$label"
        fi
    done
}

select_catalogue_entries() {
    local answer item number match
    local -a requested available
    SELECTED=()
    available=(
        ${NATIVE_AVAILABLE[@]+"${NATIVE_AVAILABLE[@]}"}
    )
    if (( ${#available[@]} == 0 )); then
        info 'Aucune application du catalogue ne peut être sélectionnée.'
        return 0
    fi
    step 'Choisir les applications à retirer'
    info 'Saisir les numéros ou les noms exacts, séparés par des espaces ou des virgules.'
    info 'tout ou pacman = tous les paquets installés et admissibles du catalogue'
    info 'Ces choix visent les entrées installées et admissibles du catalogue affiché.'
    while true; do
        SELECTED=()
        printf '\n  Sélection (Entrée ou q pour annuler) : '
        if ! IFS= read -r answer; then answer=''; fi
        IFS=$' \t' read -r -a requested <<< "${answer//,/ }"
        if (( ${#requested[@]} == 0 )); then return 0; fi
        if (( ${#requested[@]} == 1 )); then
            case "${requested[0]}" in
                q|Q) return 0 ;;
                tout|TOUT) SELECTED=("${available[@]}"); return 0 ;;
                pacman) SELECTED=(${NATIVE_AVAILABLE[@]+"${NATIVE_AVAILABLE[@]}"}); return 0 ;;
            esac
        fi
        for item in "${requested[@]}"; do
            match=''
            for number in "${available[@]}"; do
                if [[ "$item" == "$number" || "$item" == "${CATALOGUE_NAMES[number]}" ]]; then
                    match="$number"
                    break
                fi
            done
            if [[ -z "$match" ]]; then
                warn "Entrée indisponible : $item. Refaire la sélection."
                continue 2
            fi
            if ! contains_line "$(printf '%s\n' ${SELECTED[@]+"${SELECTED[@]}"})" "$match"; then
                SELECTED+=("$match")
            fi
        done
        return 0
    done
}

if $CATALOGUE_MODE; then
    if $APPLY && [[ ! -t 0 || ! -t 1 ]]; then
        fatal 'Un terminal interactif est requis pour appliquer.'
    fi
    show_catalogue
    if $LIST || [[ ! -t 0 || ! -t 1 ]]; then exit 0; fi
    select_catalogue_entries
    for number in ${SELECTED[@]+"${SELECTED[@]}"}; do
        NATIVE+=("${CATALOGUE_NAMES[number]}")
    done
    if (( ${#NATIVE[@]} == 0 )); then bilan_annule 'Aucune cible sélectionnée.'; info 'Aucune cible sélectionnée.'; exit 0; fi
fi
if (( ${#CONFIGS[@]} > 0 )); then check_config_home; fi

check_config_parents() {
    local parent="${1%/*}"
    while [[ "$parent" != "$HOME" ]]; do
        [[ ! -L "$parent" && ( ! -e "$parent" || -d "$parent" ) ]] ||
            fatal "Dossier parent redirigé ou non valide : $parent."
        parent="${parent%/*}"
    done
}
add_config() {
    local path="$1" planned
    check_config_parents "$path"
    for planned in ${CONFIG_TARGETS[@]+"${CONFIG_TARGETS[@]}"}; do
        [[ "$path" != "$planned" ]] || return 0
        [[ "$path" != "$planned/"* && "$planned" != "$path/"* ]] ||
            fatal "Chemins de configuration imbriqués : $planned et $path."
    done
    if [[ -e "$path" || -L "$path" ]]; then
        [[ -f "$path" || -d "$path" || -L "$path" ]] || fatal "Fichier spécial refusé : $path."
        CONFIG_TARGETS+=("$path")
        CONFIG_IDS+=("$(stat -c '%d:%i:%f' -- "$path")")
    else
        status_line "$BLUE" 'Configuration absente' "$path"
    fi
}

preview_native_removal() {
    # Pacman accepte --nosave (-n) uniquement pour la désinstallation réelle.
    pacman -R --print --print-format '%n %v' -- "$@"
}

read_plan() {
    local installed target files path entry
    NATIVE_TARGETS=()
    ETC_TARGETS=()
    CONFIG_TARGETS=()
    CONFIG_IDS=()
    NATIVE_TRANSACTION=''
    if (( ${#NATIVE[@]} > 0 )); then
        command -v pacman >/dev/null || fatal 'Pacman est requis pour les paquets natifs.'
        installed=$(pacman -Qq) || fatal 'Lecture de la base Pacman impossible.'
        for target in "${NATIVE[@]}"; do
            contains_line "$installed" "$target" || { status_line "$BLUE" 'Paquet absent' "$target"; continue; }
            if ! contains_line "$(printf '%s\n' ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"})" "$target"; then NATIVE_TARGETS+=("$target"); fi
        done
        if (( ${#NATIVE_TARGETS[@]} > 0 )); then
            NATIVE_TRANSACTION=$(preview_native_removal ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}) ||
                fatal 'Pacman n’a pas pu préparer le plan de suppression. Voir le diagnostic ci-dessus.'
            files=$(pacman -Qlq -- ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}) || fatal 'Inventaire des fichiers Pacman impossible.'
            while IFS= read -r path; do
                [[ "$path" == /etc/* && "$path" != */ ]] || continue
                relative_path "${path#/}" || fatal "Chemin système non valide : $path."
                ETC_TARGETS+=("$path")
            done <<< "$files"
        fi
    fi
    if $CATALOGUE_MODE; then
        for entry in "${NATIVE_CATALOGUE[@]}"; do
            [[ "$entry" == *:* ]] || continue
            contains_line "$(printf '%s\n' ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"})" "${entry%%:*}" || continue
            path="${entry#*:}"
            relative_path "$path" || fatal "Chemin de configuration invalide dans le catalogue : $path."
            check_config_home
            add_config "$CONFIG_HOME/$path"
        done
    fi
    for path in ${CONFIGS[@]+"${CONFIGS[@]}"}; do add_config "$CONFIG_HOME/$path"; done
}

plan_signature() {
    printf '%s\0' "$NATIVE_TRANSACTION" ${ETC_TARGETS[@]+"${ETC_TARGETS[@]}"} '' ${CONFIG_TARGETS[@]+"${CONFIG_TARGETS[@]}"} '' ${CONFIG_IDS[@]+"${CONFIG_IDS[@]}"} |
        sha256sum
}

step '1 · Examiner les cibles'
read_plan
if (( ${#NATIVE_TARGETS[@]} > 0 )); then
    printf '%s\n' "$NATIVE_TRANSACTION"
    show_command sudo pacman -Rn -- ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}
    for path in ${ETC_TARGETS[@]+"${ETC_TARGETS[@]}"}; do status_line "$VIOLET" 'À archiver si présent' "$path"; done
fi
for path in ${CONFIG_TARGETS[@]+"${CONFIG_TARGETS[@]}"}; do status_line "$CYAN" 'À mettre de côté' "$path"; done
if (( ${#NATIVE_TARGETS[@]} + ${#CONFIG_TARGETS[@]} == 0 )); then
    bilan_conforme
    status_line "$BLUE" 'Déjà absentes' 'Aucune cible à retirer.'
    exit 0
fi
if ! $APPLY; then status_line "$CYAN" 'Simulation' 'Utiliser --apply pour revoir puis confirmer ce plan.'; exit 0; fi

[[ -t 0 && -t 1 ]] || fatal 'Un terminal interactif est requis pour appliquer.'
if (( ${#NATIVE_TARGETS[@]} > 0 )); then command -v sudo >/dev/null || fatal 'sudo est requis pour les paquets natifs.'; fi
warn 'Fermer les applications concernées avant la purge. Une désinstallation peut affecter une application ou un service en cours d’utilisation.'
printf 'Taper PURGER pour confirmer le plan : '
IFS= read -r answer || fatal 'Confirmation non reçue.'
if [[ "$answer" != PURGER ]]; then bilan_annule 'Purge refusée avant désinstallation.'; info 'Purge annulée.'; exit 0; fi
bilan_verrou || exit 1
approved=$(plan_signature)
read_plan
[[ "$(plan_signature)" == "$approved" ]] || fatal 'Le plan a changé. Relancer pour le vérifier.'

on_exit() {
    local status=$1
    if (( status != 0 )) && [[ -n "$SNAPSHOT" ]]; then
        warn "Purge incomplète. Consulter les messages ci-dessus et les sauvegardes : $SNAPSHOT"
    fi
    bilan_print "$status"
}
trap 'on_exit "$?"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

step '2 · Créer la sauvegarde'
umask 077
SNAPSHOT=$(mktemp -d "$HOME/.cachyos-purge.XXXXXXXX") || fatal 'Création du dossier de sauvegarde impossible.'
status_line "$VIOLET" 'Sauvegarde' "$SNAPSHOT"
printf '%s\n' "$NATIVE_TRANSACTION" > "$SNAPSHOT/paquets.txt"
printf '%s\n' ${CONFIG_TARGETS[@]+"${CONFIG_TARGETS[@]}"} > "$SNAPSHOT/configurations.txt"
if (( ${#ETC_TARGETS[@]} > 0 )); then
    # Les chemins proviennent de Pacman. Refuser les parents symboliques avant la lecture root.
    printf '%s\0' ${ETC_TARGETS[@]+"${ETC_TARGETS[@]}"} | sudo bash -c '
        set -euo pipefail
        candidates() {
            while IFS= read -r -d "" file; do
                parent=${file%/*}
                while [[ -n "$parent" ]]; do
                    [[ ! -L "$parent" ]] || { printf "Parent symbolique : %s\n" "$parent" >&2; exit 1; }
                    parent=${parent%/*}
                done
                if [[ -L "$file" || -f "$file" ]]; then
                    printf "%s\0" "${file#/}"
                elif [[ -e "$file" && ! -d "$file" ]]; then
                    printf "Fichier spécial : %s\n" "$file" >&2
                    exit 1
                fi
            done
        }
        candidates | tar -C / --acls --xattrs --no-recursion --null -T - -czf -
    ' > "$SNAPSHOT/etc.tar.gz.stage" ||
        fatal 'Archivage système incomplet. Aucune désinstallation lancée.'
    mv -- "$SNAPSHOT/etc.tar.gz.stage" "$SNAPSHOT/etc.tar.gz"
fi

# Préparer la récupération avant tout retrait : conserver aussi une copie initiale
# des réglages, au cas où un hook de désinstallation les modifierait.
for index in "${!CONFIG_TARGETS[@]}"; do
    path="${CONFIG_TARGETS[index]}"
    check_config_parents "$path"
    [[ "$(stat -c '%d:%i:%f' -- "$path")" == "${CONFIG_IDS[index]}" ]] || fatal "Configuration changée avant sauvegarde : $path"
    destination="$SNAPSHOT/avant-personnel/${path#"$HOME/"}"
    mkdir -p -- "${destination%/*}"
    cp -a -- "$path" "$destination" || fatal 'Sauvegarde personnelle incomplète ; aucun retrait lancé.'
done
{
    printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail'
    printf 'EXPECTED_HOME=%q\n' "$HOME"
    cat <<'RESTORE'
[[ $EUID -ne 0 && "$HOME" == "$EXPECTED_HOME" ]] || { echo 'Restaurer depuis le compte original, sans sudo.' >&2; exit 1; }
restore_one() {
    local saved="$1" target="$2" initial="$3" parent source method
    [[ "$target" == "$HOME/"* ]] || return 1
    parent="${target%/*}"
    while [[ "$parent" != "$HOME" ]]; do
        [[ ! -L "$parent" && ( ! -e "$parent" || -d "$parent" ) ]] || { echo "Parent redirigé : $parent" >&2; return 1; }
        parent="${parent%/*}"
    done
    if [[ -e "$target" || -L "$target" ]]; then echo "Destination existante, conservée : $target" >&2; return 1; fi
    if [[ -e "$saved" || -L "$saved" ]]; then source="$saved"; method=move
    elif [[ -e "$initial" || -L "$initial" ]]; then source="$initial"; method=copy
    else echo "Sauvegarde absente : $target" >&2; return 1; fi
    printf 'Restaurer %s depuis %s\n' "$target" "$source"
    mkdir -p -- "${target%/*}"
    if [[ "$method" == move ]]; then mv -T -- "$source" "$target"; else cp -a -- "$source" "$target"; fi
}
printf 'Cette restauration remet uniquement les réglages sauvegardés ; aucun paquet ne sera installé.\n'
printf 'Fermer les applications. Les destinations existantes seront refusées.\n'
printf 'Taper RESTAURER pour continuer : '
IFS= read -r reply
[[ "$reply" == RESTAURER ]] || exit 1
result=0
RESTORE
    for path in ${CONFIG_TARGETS[@]+"${CONFIG_TARGETS[@]}"}; do
        printf 'restore_one %q %q %q || result=1\n' "$SNAPSHOT/fichiers/${path#"$HOME/"}" "$path" "$SNAPSHOT/avant-personnel/${path#"$HOME/"}"
    done
    printf '%s\n' 'exit "$result"'
} > "$SNAPSHOT/restaurer.sh"
{
    printf 'Réglages : examiner puis lancer bash %q depuis le compte original.\n' "$SNAPSHOT/restaurer.sh"
    printf 'Les destinations existantes ne sont jamais écrasées.\n'
    printf 'avant-personnel/ garde les copies précédant toute désinstallation.\n'
    if (( ${#NATIVE_TARGETS[@]} > 0 )); then
        printf 'Paquets : examiner puis réinstaller les versions disponibles avec\n  '
        printf '%q ' sudo pacman -Syu -- ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}
        printf '\nCette mise à jour complète doit être autorisée séparément.\n'
    fi
    printf 'etc.tar.gz garde les fichiers système recensés ; examiner tar -tzf avant toute restauration.\n'
} > "$SNAPSHOT/RETOUR-ARRIERE.txt"
bilan_note "Récupération des réglages : bash \"$SNAPSHOT/restaurer.sh\""

step '3 · Désinstaller les applications'
if (( ${#NATIVE_TARGETS[@]} > 0 )); then
    current_transaction=$(preview_native_removal ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}) ||
        fatal 'La suppression des paquets natifs est devenue impossible.'
    [[ "$current_transaction" == "$NATIVE_TRANSACTION" ]] || fatal 'Le plan Pacman a changé depuis la sauvegarde.'
    bilan_debut
    sudo pacman -Rn -- ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"} || fatal 'La désinstallation Pacman a échoué ou a été annulée.'
    installed=$(pacman -Qq) || fatal 'Lecture de l’état Pacman après la tentative impossible.'
    for target in ${NATIVE_TARGETS[@]+"${NATIVE_TARGETS[@]}"}; do
        if contains_line "$installed" "$target"; then fatal "Paquet encore installé : $target."; fi
        bilan_action "Paquet retiré et absence vérifiée : $target"
        status_line "$GREEN" 'Paquet retiré' "$target"
    done
fi

step '4 · Mettre de côté les configurations'
for index in "${!CONFIG_TARGETS[@]}"; do
    path="${CONFIG_TARGETS[index]}"
    check_config_parents "$path"
    if [[ ! -e "$path" && ! -L "$path" ]]; then bilan_ignore "Configuration déjà absente : $path"; status_line "$BLUE" 'Configuration déjà absente' "$path"; continue; fi
    [[ "$(stat -c '%d:%i:%f' -- "$path")" == "${CONFIG_IDS[index]}" ]] ||
        fatal "Configuration remplacée depuis l’aperçu : $path."
    destination="$SNAPSHOT/fichiers/${path#"$HOME/"}"
    mkdir -p -- "${destination%/*}"
    [[ "$(stat -c '%d' -- "$path")" == "$(stat -c '%d' -- "$SNAPSHOT")" ]] ||
        fatal "Mettre de côté manuellement, sur le même système de fichiers : $path."
    bilan_debut
    mv -T -- "$path" "$destination"
    bilan_action "Configuration mise de côté : $path"
    status_line "$VIOLET" 'Configuration sauvegardée' "$path"
done
BILAN_TOTAUX="${#NATIVE_TARGETS[@]} paquet(s) Pacman retiré(s)."
