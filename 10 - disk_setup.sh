#!/usr/bin/env bash
# Labels et propriété des quatre volumes de données ext4 de Gabriel.
set -euo pipefail
export LC_ALL=C PATH=/usr/bin:/bin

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
bilan_init "10 · Disques secondaires" "$@"

OWNER=gabriel
UUIDS=(
    58cdcfb4-b7c7-45aa-9d27-97d3567e77ba
    7c61158b-ac8c-42e6-90ed-1f659acf4335
    cab0291d-9a2a-4110-a02f-6783238dcda3
    d594fd69-fb7d-485a-aab4-272da6bee7e0
)
LABELS=('Backup Medias' 'Disque Samsung' 'Medias' 'SSD')
FSTAB=/etc/fstab
BOOT_MOUNT_OPTIONS=defaults,nofail

bilan_couleurs 1
step() { BILAN_ETAPE="$*"; printf '\n%b── %s%b\n' "$CYAN" "$1" "$RESET"; }
status() { printf '  %b[%s]%b %s\n' "$1" "$2" "$RESET" "$3"; }
fatal() { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$1" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage : bash "10 - disk_setup.sh" [--dry-run]

Sans option : affiche les quatre volumes et propose de continuer dans un terminal.
--dry-run   Affiche seulement l’inventaire et le plan, sans sudo.
--help      Affiche cette aide.

Le plan comprend le montage automatique des volumes au démarrage via /etc/fstab.
Le script demande sudo avant les vérifications administrateur. Les volumes
doivent être démontés et toute modification exige la saisie d’APPLIQUER.
HELP
}

MODE=interactive
case "$#:${1:-}" in
    0:) ;;
    1:--dry-run) MODE=preview ;;
    1:--help|1:-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

step 'CachyOS · Volumes secondaires'
if [[ "$MODE" == preview || ! -t 0 || ! -t 1 ]]; then
    MODE=preview
    status "$CYAN" 'Simulation' 'Aucun sudo nécessaire. L’inventaire sera lu sans monter les volumes.'
else
    status "$CYAN" 'Privilèges' 'L’inventaire est en lecture seule. Les modifications nécessitent sudo et une confirmation.'
fi

[[ "$(uname -s)" == Linux ]] || fatal 'Ce script nécessite Linux.'
cachyos_require || exit 1
OWNER_UID=$(id -u "$OWNER") || fatal "Compte introuvable : $OWNER."
(( OWNER_UID != 0 )) || fatal 'Le compte cible doit avoir un UID différent de 0.'
for tool in lsblk findmnt; do
    command -v "$tool" >/dev/null || fatal "Outil manquant : $tool."
done

mounted_device_numbers() {
    findmnt --kernel --noheadings --raw -o MAJ:MIN
}

discover() {
    local inventory mounted wanted uuid device fs kind node found actual label_plan i
    inventory=$(lsblk -lpn -o UUID,PATH,FSTYPE,TYPE,MAJ:MIN) ||
        fatal 'Inventaire des volumes indisponible.'
    mounted=$(mounted_device_numbers) ||
        fatal 'Table des montages indisponible.'
    DEVICES=() NODES=()
    ALL_OFFLINE=true
    for i in "${!UUIDS[@]}"; do
        wanted="${UUIDS[i]}" found=0
        while read -r uuid device fs kind node; do
            [[ "$uuid" == "$wanted" ]] || continue
            (( found += 1 ))
            [[ "$fs" == ext4 && "$kind" == part && "$device" == /dev/* &&
               -b "$device" && "$node" =~ ^[0-9]+:[0-9]+$ ]] ||
                fatal "La cible $wanted doit être une partition ext4."
            DEVICES[i]="$device" NODES[i]="$node"
        done <<< "$inventory"
        (( found == 1 )) || fatal "Une seule partition est attendue pour ${LABELS[i]} ($wanted), relevé : $found."
        actual=$(lsblk --nodeps --noheadings -o LABEL -- "${DEVICES[i]}") ||
            fatal "Lecture du label impossible sur ${DEVICES[i]}."
        if [[ "$actual" == "${LABELS[i]}" ]]; then
            label_plan="label « $actual » déjà correct"
        else
            label_plan="label « ${actual:-sans label} » → « ${LABELS[i]} »"
        fi
        if [[ $'\n'"$mounted"$'\n' == *$'\n'"${NODES[i]}"$'\n'* ]]; then
            ALL_OFFLINE=false
            status "$YELLOW" 'Monté' "${DEVICES[i]} · $label_plan"
        else
            status "$CYAN" 'Démonté' "${DEVICES[i]} · $label_plan"
        fi
    done
}

step '1 · Examiner les quatre partitions'
discover
printf '  Propriétaire prévu pour la racine et son contenu : %s (UID %s).\n' "$OWNER" "$OWNER_UID"
printf '  Montage automatique au démarrage prévu sous /mnt :\n'
for label in "${LABELS[@]}"; do printf '    /mnt/%s\n' "$label"; done
if [[ "$MODE" == preview ]]; then exit 0; fi
while ! $ALL_OFFLINE; do
    status "$YELLOW" 'Montage' 'Fermer les fichiers ouverts et démonter les volumes signalés depuis le gestionnaire de fichiers.'
    printf '  Entrée pour actualiser, q pour quitter : '
    if ! IFS= read -r answer || [[ "$answer" == [qQ] ]]; then
        bilan_annule 'Annulé depuis le menu des volumes.'
        printf '  Opération annulée.\n'
        exit 0
    fi
    discover
done
if (( EUID != 0 )); then
    printf '  Continuer vers les vérifications avec sudo ? [o/N] '
    if ! IFS= read -r answer || [[ "$answer" != [oO] && "$answer" != oui ]]; then
        bilan_annule 'Élévation avec sudo refusée.'
        printf '  Opération annulée.\n'
        exit 0
    fi
    command -v sudo >/dev/null || fatal 'Outil manquant : sudo.'
    script_path=$(realpath -e -- "${BASH_SOURCE[0]}") || fatal 'Chemin du script introuvable.'
    exec sudo -- /usr/bin/bash -- "$script_path"
fi

# Accords distincts : aucun changement de propriétaire implicite.
DO_LABELS=false DO_MOUNTS=false DO_OWNER=false
for choice in labels montages proprietaires; do
    case "$choice" in
        labels) question='Préparer le changement des labels ?' ;;
        montages) question='Préparer les montages automatiques dans fstab ?' ;;
        proprietaires) question="Préparer le changement récursif de propriétaire vers $OWNER (tous les fichiers concernés) ?" ;;
    esac
    printf '%s [o/N] ' "$question"
    IFS= read -r answer || answer=''
    case "$answer" in
        o|O|oui|OUI)
            case "$choice" in labels) DO_LABELS=true ;; montages) DO_MOUNTS=true ;; proprietaires) DO_OWNER=true ;; esac ;;
    esac
done
if ! $DO_LABELS && ! $DO_MOUNTS && ! $DO_OWNER; then bilan_annule 'Aucune opération sélectionnée.'; exit 0; fi
if $DO_OWNER; then
    for tool in getfacl getfattr xargs; do
        command -v "$tool" >/dev/null || fatal "Outil requis pour sauvegarder les permissions : $tool. Aucun outil installé automatiquement."
    done
fi

for tool in blkid blockdev chown cmp cp e2label find findfs flock mkdir mktemp mount mountpoint mv realpath rm rmdir sha256sum umount; do
    command -v "$tool" >/dev/null || fatal "Outil manquant : $tool."
done

require_offline_device() {
    local device="$1" expected_uuid="$2" node="$3" mounted actual_uuid actual_type actual_node read_only
    actual_uuid=$(blkid -p -s UUID -o value -- "$device") ||
        fatal "Impossible de lire l’UUID sur $device."
    [[ "$actual_uuid" == "$expected_uuid" ]] ||
        fatal "UUID inattendu sur $device : $actual_uuid (attendu : $expected_uuid)."
    actual_type=$(blkid -p -s TYPE -o value -- "$device") ||
        fatal "Impossible de lire le type de système de fichiers sur $device."
    [[ "$actual_type" == ext4 ]] || fatal "Type inattendu sur $device : $actual_type (attendu : ext4)."
    # La présentation tabulaire de lsblk ajoute des espaces autour de MAJ:MIN.
    actual_node=$(lsblk --nodeps --noheadings --raw -o MAJ:MIN -- "$device") ||
        fatal "Impossible de lire le numéro de périphérique de $device."
    [[ "$actual_node" == "$node" ]] ||
        fatal "Numéro de périphérique inattendu sur $device : $actual_node (attendu : $node)."
    mounted=$(mounted_device_numbers) ||
        fatal 'Table des montages indisponible.'
    [[ $'\n'"$mounted"$'\n' != *$'\n'"$node"$'\n'* ]] || fatal "$device est monté."
    # Certaines versions de blockdev traitent le séparateur -- comme une commande.
    read_only=$(blockdev --getro "$device") || fatal "Impossible de vérifier l’accès en écriture sur $device."
    [[ "$read_only" == 0 ]] || fatal "$device est en lecture seule."
}

verify_targets() {
    local i
    for i in "${!UUIDS[@]}"; do
        require_offline_device "${DEVICES[i]}" "${UUIDS[i]}" "${NODES[i]}"
    done
}

check_mount_directory() {
    local target="$1" entries
    [[ -d /mnt && ! -L /mnt && ! -L "$target" ]] || fatal "Point de montage redirigé ou parent absent : $target."
    if [[ -e "$target" ]]; then
        [[ -d "$target" ]] || fatal "Le point de montage n’est pas un dossier : $target."
        if mountpoint -q -- "$target"; then fatal "Point de montage déjà utilisé : $target."; fi
        entries=$(find "$target" -mindepth 1 -maxdepth 1 -printf x -quit) ||
            fatal "Impossible de lire $target."
        [[ -z "$entries" ]] || fatal "Point de montage non vide : $target."
    fi
}

plan_boot_mounts() {
    local source target fs options dump pass rest resolved canonical tag i path expected
    local -a present=()
    [[ -f "$FSTAB" && ! -L "$FSTAB" ]] || fatal "$FSTAB doit être un fichier ordinaire."
    FSTAB_BEFORE=$(sha256sum -- "$FSTAB") || fatal "Impossible de lire $FSTAB."
    FSTAB_LINES=()
    while read -r source target fs options dump pass rest || [[ -n "$source" ]]; do
        [[ -n "$source" && "$source" != \#* ]] || continue
        source="${source//\\040/ }"
        target="${target//\\040/ }"
        target="${target//\\011/$'\t'}"
        resolved=''
        tag=''
        case "$source" in
            UUID=*|LABEL=*|PARTUUID=*|PARTLABEL=*)
                tag="${source#*=}"
                if [[ "$tag" == \"*\" || "$tag" == \'*\' ]]; then tag="${tag:1:${#tag}-2}"; fi
                source="${source%%=*}=$tag"
                resolved=$(findfs "$source" 2>/dev/null) || resolved=''
                ;;
            /dev/*) resolved="$source" ;;
        esac
        if [[ -n "$resolved" ]]; then resolved=$(realpath -m -- "$resolved") || fatal "Chemin de périphérique invalide : $resolved."; fi
        canonical="$target"
        if [[ "$target" == /* ]]; then canonical=$(realpath -m -- "$target") || fatal "Chemin fstab invalide : $target."; fi
        for i in "${!UUIDS[@]}"; do
            path="/mnt/${LABELS[i]}"
            expected="UUID=${UUIDS[i]}"
            if [[ "$source" == "$expected" && "$target" == "$path" && "$fs" == ext4 &&
                  "$options" == "$BOOT_MOUNT_OPTIONS" && "$dump" == 0 && "$pass" == 2 &&
                  -z "${present[i]:-}" ]]; then
                present[i]=true
            elif [[ "$source" == "$expected" || "$source" == "LABEL=${LABELS[i]}" ||
                    "$resolved" == "${DEVICES[i]}" || "$canonical" == "$path" ]]; then
                fatal "Entrée existante en conflit dans $FSTAB : $source → $target."
            fi
        done
    done < "$FSTAB"
    for i in "${!UUIDS[@]}"; do
        path="/mnt/${LABELS[i]}"
        check_mount_directory "$path"
        if [[ "${present[i]:-}" != true ]]; then
            FSTAB_LINES+=("UUID=${UUIDS[i]} ${path// /\\040} ext4 $BOOT_MOUNT_OPTIONS 0 2")
        fi
    done
    [[ "$(sha256sum -- "$FSTAB")" == "$FSTAB_BEFORE" ]] || fatal "$FSTAB a changé pendant la lecture."
}

step '2 · Confirmer les changements'
verify_targets
FSTAB_LINES=()
if $DO_MOUNTS; then plan_boot_mounts; fi
status "$GREEN" 'Prêt' 'Les quatre partitions ext4 sont identifiées par UUID, démontées et accessibles en écriture.'
printf '  Entrées de montage à ajouter dans %s : %s. Un disque absent ne bloque pas le démarrage.\n' "$FSTAB" "${#FSTAB_LINES[@]}"
if $DO_OWNER; then
    status "$YELLOW" 'Attention' 'Le changement de propriétaire touche tous les fichiers concernés. Les ACL et attributs étendus seront relevés, mais leur restauration restera une action distincte à examiner.'
fi
printf '  Les groupes sont conservés. Un relevé des propriétaires d’origine précède chaque changement.\n'
printf '  Taper APPLIQUER pour continuer : '
IFS= read -r answer || fatal 'Confirmation interrompue.'
if [[ "$answer" != APPLIQUER ]]; then bilan_annule 'Application des changements refusée.'; printf '  Opération annulée.\n'; exit 0; fi

umask 077
exec 9>/run/cachyos-disk-setup.lock || fatal 'Impossible d’ouvrir le verrou.'
flock -n 9 || fatal 'Une autre exécution est déjà en cours.'
# Revalider toutes les cibles avant d’ouvrir la première en écriture.
verify_targets
if $DO_MOUNTS; then [[ "$(sha256sum -- "$FSTAB")" == "$FSTAB_BEFORE" ]] || fatal "$FSTAB a changé depuis le plan."; fi

SNAPSHOT=$(mktemp -d /var/tmp/cachyos-disques.XXXXXXXX) || fatal 'Création du relevé impossible.'
MOUNT_DIR="$SNAPSHOT/volume"
FSTAB_STAGE=''
FSTAB_INSTALLED=false
CREATED_MOUNT_PATHS=()
cleanup() {
    local result=$? path
    if mountpoint -q -- "$MOUNT_DIR"; then
        if ! umount -- "$MOUNT_DIR"; then
            status "$RED" 'Échec' "Montage encore actif : $MOUNT_DIR." >&2
            result=1
        fi
    fi
    if [[ -d "$MOUNT_DIR" ]] && ! mountpoint -q -- "$MOUNT_DIR"; then rmdir -- "$MOUNT_DIR" || result=1; fi
    if [[ -n "$FSTAB_STAGE" ]]; then rm -f -- "$FSTAB_STAGE" || result=1; fi
    if (( result != 0 )) && ! $FSTAB_INSTALLED; then
        for path in ${CREATED_MOUNT_PATHS[@]+"${CREATED_MOUNT_PATHS[@]}"}; do rmdir -- "$path" || result=1; done
    fi
    bilan_print "$result"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -- "$MOUNT_DIR"
cat > "$SNAPSHOT/RETOUR-ARRIERE.txt" <<'UNDO'
Examiner journal.tsv avant toute restauration : les volumes peuvent être partiellement traités.
Les fichiers .label gardent les labels initiaux. fstab.avant, s’il existe, garde
le fichier avant modification ; comparer avec le fichier actuel avant restauration.
Les relevés .proprietaires contiennent UID, GID, mode, inode et chemin séparés par NUL.
Les .acl et .xattrs gardent les métadonnées avant chown. Ils ne sauvegardent pas les données.
Pour restaurer les métadonnées, il faut d’abord démonter puis identifier le même
volume par UUID et le remonter au même point temporaire. Vérifier que les inodes
et fichiers n’ont pas changé avant de préparer setfacl --restore et setfattr --restore.
Ne pas exécuter ces commandes aveuglément : les modifications ultérieures seraient écrasées.
Une sauvegarde du contenu des disques reste nécessaire pour une récupération complète.
UNDO
printf 'Point temporaire utilisé : %s\n' "$MOUNT_DIR" >> "$SNAPSHOT/RETOUR-ARRIERE.txt"
printf 'État\tUUID\tPériphérique\tLabel prévu\n' > "$SNAPSHOT/journal.tsv"

if $DO_MOUNTS; then
for label in "${LABELS[@]}"; do
    path="/mnt/$label"
    check_mount_directory "$path"
    if [[ ! -d "$path" ]]; then
        mkdir -m 0755 -- "$path" || fatal "Impossible de créer $path."
        CREATED_MOUNT_PATHS+=("$path")
    fi
done
fi
if (( ${#FSTAB_LINES[@]} > 0 )); then
    cp --preserve=all -- "$FSTAB" "$SNAPSHOT/fstab.avant" || fatal "Sauvegarde de $FSTAB impossible."
    [[ "$(sha256sum -- "$FSTAB")" == "$FSTAB_BEFORE" ]] &&
        cmp -s -- "$FSTAB" "$SNAPSHOT/fstab.avant" || fatal "$FSTAB a changé depuis le plan."
    FSTAB_STAGE=$(mktemp /etc/.cachyos-fstab.XXXXXXXX) || fatal 'Préparation du fichier fstab impossible.'
    cp --preserve=all -- "$SNAPSHOT/fstab.avant" "$FSTAB_STAGE" || fatal 'Copie du fichier fstab impossible.'
    printf '\n# CachyOS : volumes secondaires\n%s\n' "${FSTAB_LINES[@]}" >> "$FSTAB_STAGE" ||
        fatal 'Écriture du fichier fstab préparé impossible.'
    findmnt --verify --tab-file "$FSTAB_STAGE" > "$SNAPSHOT/fstab.verification" 2>&1 ||
        fatal "Le fichier fstab préparé a échoué à la vérification. Voir $SNAPSHOT/fstab.verification."
fi

for i in "${!UUIDS[@]}"; do
    uuid="${UUIDS[i]}" device="${DEVICES[i]}" label="${LABELS[i]}" node="${NODES[i]}"
    step "3 · Traiter $label ($device)"
    require_offline_device "$device" "$uuid" "$node"
    BILAN_VOLUME_MODIFIE=false
    old_label=$(e2label "$device") || fatal "Lecture du label de $device impossible."
    printf '%s\n' "$old_label" > "$SNAPSHOT/$uuid.label"
    if $DO_OWNER; then
    bilan_debut
    mount -t ext4 -o nosuid,nodev,noexec -- "$device" "$MOUNT_DIR" ||
        fatal "Montage temporaire impossible : $device."
    mount_identity=$(findmnt --kernel --noheadings --raw --mountpoint "$MOUNT_DIR" -o MAJ:MIN,FSTYPE,FSROOT) ||
        fatal 'Identité du montage temporaire indisponible.'
    [[ "$mount_identity" == "$node ext4 /" ]] || fatal 'Le montage temporaire ne correspond pas au volume attendu.'

    # Conserver ACL, modes et attributs étendus (dont capacités) avant chown.
    # Les chemins absolus correspondent au point de montage temporaire enregistré.
    find -P "$MOUNT_DIR" -xdev ! -uid "$OWNER_UID" -print0 |
        xargs -0 -r getfacl --absolute-names --numeric --physical -- > "$SNAPSHOT/$uuid.acl" || fatal 'Relevé ACL incomplet ; aucun chown lancé.'
    find -P "$MOUNT_DIR" -xdev ! -uid "$OWNER_UID" -print0 |
        xargs -0 -r getfattr --no-dereference --absolute-names --dump --match='.*' --encoding=hex -- > "$SNAPSHOT/$uuid.xattrs" || fatal 'Relevé des attributs incomplet ; aucun chown lancé.'
    # Relevé des entrées qui changent : UID, GID, mode, inode et chemin relatif,
    # avec séparateurs NUL pour conserver aussi les caractères spéciaux.
    status "$CYAN" 'Relevé' 'Lecture des propriétaires sur ce volume.'
    find -P "$MOUNT_DIR" -xdev ! -uid "$OWNER_UID" -printf '%U\0%G\0%m\0%i\0%P\0' > "$SNAPSHOT/$uuid.proprietaires" ||
        fatal "Relevé des propriétaires incomplet pour $label."
    if [[ -s "$SNAPSHOT/$uuid.proprietaires" ]]; then
        BILAN_VOLUME_MODIFIE=true
        printf 'Propriété en cours\t%s\t%s\t%s\n' "$uuid" "$device" "$label" >> "$SNAPSHOT/journal.tsv"
        status "$CYAN" 'Propriété' "Attribution des entrées concernées à $OWNER."
        find -P "$MOUNT_DIR" -xdev ! -uid "$OWNER_UID" -execdir chown -h -- "+$OWNER_UID" '{}' + ||
            fatal "Changement de propriétaire incomplet pour $label. Voir le relevé."
    else
        status "$GREEN" 'Propriété' "Toutes les entrées appartiennent déjà à $OWNER."
    fi
    remaining=$(find -P "$MOUNT_DIR" -xdev ! -uid "$OWNER_UID" -print -quit) ||
        fatal "Vérification de la propriété impossible pour $label."
    [[ -z "$remaining" ]] || fatal "Une entrée appartient encore à un autre compte : $remaining."
    if [[ -s "$SNAPSHOT/$uuid.proprietaires" ]]; then
        bilan_action "$label : propriétaires attribués à $OWNER et vérifiés."
    fi
    umount -- "$MOUNT_DIR" || fatal "Démontage temporaire impossible : $device."

    fi

    require_offline_device "$device" "$uuid" "$node"
    if $DO_LABELS && [[ "$old_label" != "$label" ]]; then
        BILAN_VOLUME_MODIFIE=true
        e2label "$device" "$label" || fatal "Impossible d’appliquer le label « $label »."
    fi
    if $DO_LABELS; then [[ "$(e2label "$device")" == "$label" ]] || fatal "Le label final de $device est inattendu."; fi
    if $DO_LABELS && [[ "$old_label" != "$label" ]]; then
        bilan_action "$label : label remplacé et vérifié (ancien : ${old_label:-sans label})."
    fi
    printf 'Vérifié\t%s\t%s\t%s\n' "$uuid" "$device" "$label" >> "$SNAPSHOT/journal.tsv"
    if ! $BILAN_VOLUME_MODIFIE; then
        bilan_ignore "$label : aucune modification nécessaire pour les opérations sélectionnées."
    fi
    status "$GREEN" 'Vérifié' "Opérations sélectionnées vérifiées pour $label."
done

step '4 · Activer le montage au démarrage'
if [[ -n "$FSTAB_STAGE" ]]; then
    [[ -f "$FSTAB" && ! -L "$FSTAB" && "$(sha256sum -- "$FSTAB")" == "$FSTAB_BEFORE" ]] ||
        fatal "$FSTAB a changé. Le fichier existant est conservé."
    for label in "${LABELS[@]}"; do check_mount_directory "/mnt/$label"; done
    FSTAB_INSTALLED=true
    if ! mv -T -- "$FSTAB_STAGE" "$FSTAB"; then
        FSTAB_INSTALLED=false
        fatal "Impossible de mettre à jour $FSTAB."
    fi
    FSTAB_STAGE=''
    bilan_action 'Montage automatique enregistré dans /etc/fstab.'
fi
if (( ${#BILAN_ACTIONS[@]} == 0 )); then bilan_conforme; fi
BILAN_TOTAUX="${#UUIDS[@]} volumes vérifiés."
bilan_note 'Vérifier le montage des volumes au prochain démarrage.'
