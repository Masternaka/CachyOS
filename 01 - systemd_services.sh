#!/usr/bin/env bash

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
bilan_init "01 · Services systemd" "$@"
export LC_ALL=C

# ─── Affichage ───────────────────────────────────────────────────────────────
bilan_couleurs 1

info()   { printf '  %b[OK]%b %s\n' "$GREEN" "$RESET" "$*"; }
warn()   { printf '  %b[Attention]%b %s\n' "$YELLOW" "$RESET" "$*"; }
error()  { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$*" >&2; }
detail() { printf '  %b%-12s%b %s\n' "$BOLD" "$1" "$RESET" "$2"; }
dry()    { printf '  %b[Simulation]%b %s\n' "$CYAN" "$RESET" "$*"; }
step()   { BILAN_ETAPE="$*"; printf '\n%b── %s/3  %s%b\n' "$CYAN" "$1" "$2" "$RESET"; }
backup() { printf '  %b[Sauvegarde]%b %s\n' "$VIOLET" "$RESET" "$*"; }

show_state() {
  local label="$1" boot="$2" active="$3" boot_color="$YELLOW" active_color="$YELLOW"
  if [[ "$boot" == enabled ]]; then boot_color="$BLUE"; fi
  case "$active" in
    active) active_color="$GREEN" ;;
    failed) active_color="$STATE_RED" ;;
  esac
  printf '  %s  Démarrage %b[%s]%b  ·  État %b[%s]%b\n' \
    "$label" "$boot_color" "$boot" "$RESET" "$active_color" "$active" "$RESET"
}

# ─── Dry-run et arguments ────────────────────────────────────────────────────
usage() {
  printf 'Usage : bash "%s" [--dry-run | --help]\n' "${0##*/}"
  printf '%s\n' 'Prépare Bluetooth, fstrim.timer, paccache.timer et SSH sur demande.' \
    'Lancer avec sudo bash pour examiner puis confirmer les changements.' \
    '  --dry-run  Inspecte et décrit les actions sans modification.' \
    '  --help     Affiche cette aide.'
}
DRY_RUN=false
if (( $# > 1 )); then
  error 'Un seul argument au maximum est accepté.'
  usage >&2
  exit 2
fi
case "${1:-}" in
  '') if (( $# != 0 )); then error 'Argument vide interdit.'; exit 2; fi ;;
  --dry-run) DRY_RUN=true ;;
  --help|-h) usage; exit 0 ;;
  *) error "Option inconnue : $1"; usage >&2; exit 2 ;;
esac

# ─── Vérification root et environnement ──────────────────────────────────────
printf '%bCachyOS · Services systemd%b\n' "$BOLD" "$RESET"
if $DRY_RUN; then
  dry 'Aucun sudo nécessaire et aucune modification appliquée.'
else
  detail 'Privilèges' 'Lancer avec sudo bash pour modifier les services systemd.'
fi
step 1 'Vérifier les prérequis'
if [[ $EUID -ne 0 ]] && ! $DRY_RUN; then
  error 'Ce script doit être exécuté en tant que root (sudo).'
  exit 1
fi
cachyos_require || exit 1
for cmd in systemctl pacman; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    error "Commande requise introuvable : $cmd (CachyOS/Arch avec systemd requis)."
    exit 1
  fi
done
# Distinguer une panne du gestionnaire d'une unité absente.
if ! systemctl show --property=Version --value >/dev/null; then
  error 'Impossible de joindre le gestionnaire systemd système.'
  exit 1
fi
info 'systemctl et pacman disponibles, gestionnaire systemd joignable.'

# ─── Listes ──────────────────────────────────────────────────────────────────
UNITS=(bluetooth.service fstrim.timer paccache.timer)
WITH_SSH=false
if ! $DRY_RUN || [[ -t 0 ]]; then
  warn 'Activer SSH peut rendre la machine accessible sur le réseau selon sa configuration et le pare-feu.'
  printf 'Inclure le serveur SSH dans le plan ? [o/N] '
  if ! IFS= read -r answer; then
    bilan_annule 'Saisie interrompue avant le plan.'
    exit 0
  fi
  case "$answer" in
    o|O|oui|OUI) WITH_SSH=true; UNITS+=(sshd.service) ;;
  esac
fi
if ! $WITH_SSH; then
  detail 'SSH' 'Conserver l’état et les réglages actuels.'
  bilan_ignore 'SSH : laissé tel quel.'
fi
FAILURES=0
UNDO_FILE=''
PLAN_UNITS=()
PLAN_ENABLED=()
PLAN_ACTIVE=()

# ─── Dépendances requises ────────────────────────────────────────────────────
# Vérifier le paquet et l'unité ; bluetoothctl (bluez-utils) n'est pas requis
# pour démarrer bluetooth.service, fourni par bluez.
check_deps() {
  local unit="$1" pkg cmd=''
  case "$unit" in
    bluetooth.service) pkg=bluez ;;
    sshd.service) pkg=openssh ;;
    fstrim.timer) pkg=util-linux; cmd=fstrim ;;
    paccache.timer) pkg=pacman-contrib; cmd=paccache ;;
    *) error "Unité sans dépendance déclarée : $unit"; return 1 ;;
  esac
  if ! pacman -Q "$pkg" >/dev/null 2>&1; then
    error "$unit — paquet requis absent : $pkg. Vérifiez sa disponibilité avec pacman -Si $pkg. Voir docs/systemd-services.md."
    return 1
  fi
  if [[ -n "$cmd" ]] && ! command -v "$cmd" >/dev/null 2>&1; then
    error "$unit — commande $cmd absente malgré le paquet $pkg ; vérifiez l'installation."
    return 1
  fi
}

# Propriétés nommées : aucun filtrage approximatif du nom de l'unité.
read_state() {
  local unit="$1" output key value
  LOAD_STATE=''; ENABLED_STATE=''; ACTIVE_STATE=''
  if ! output=$(systemctl show "$unit" --property=LoadState,UnitFileState,ActiveState); then
    error "$unit — échec de lecture de l'état systemd."
    return 1
  fi
  while IFS='=' read -r key value; do
    case "$key" in
      LoadState) LOAD_STATE="$value" ;;
      UnitFileState) ENABLED_STATE="$value" ;;
      ActiveState) ACTIVE_STATE="$value" ;;
    esac
  done <<< "$output"
  if [[ "$LOAD_STATE" != loaded ]]; then
    error "$unit — unité indisponible (LoadState=${LOAD_STATE:-inconnu})."
    return 1
  fi
  case "$ENABLED_STATE" in
    enabled|enabled-runtime|disabled) ;;
    *) error "$unit — activation ${ENABLED_STATE:-inconnue} ; intervention manuelle requise (aucun démasquage automatique)."; return 1 ;;
  esac
  case "$ACTIVE_STATE" in
    active|inactive|failed) ;;
    *) error "$unit — état ${ACTIVE_STATE:-inconnu} ; attendez un état stable et relancez."; return 1 ;;
  esac
}

# ─── Retour arrière ──────────────────────────────────────────────────────────
# Enregistrer AVANT chaque modification. Ce fichier n'est jamais exécuté ici.
# Il restaure l'activation et l'état démarré/arrêté, pas les effets des tâches
# déjà exécutées (TRIM ou nettoyage du cache), ni un ancien état « failed ».
record_undo() {
  local unit="$1" enabled="$2" active="$3" candidate
  if [[ -z "$UNDO_FILE" ]]; then
    candidate=$(mktemp /var/tmp/cachyos-systemd-undo.XXXXXXXX) || return 1
    chmod 600 "$candidate" || return 1
    printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
      '# À examiner puis lancer avec sudo bash ; ne pas utiliser après d’autres changements volontaires.' \
      '# Ne restaure ni le cache supprimé, ni les effets du TRIM, ni un état failed.' \
      '[[ $EUID -eq 0 ]] || { echo "Exécutez avec sudo bash." >&2; exit 1; }' \
      'printf "Taper RESTAURER pour revenir aux états enregistrés : "' \
      'read -r reply; [[ "$reply" == RESTAURER ]] || exit 1' > "$candidate" || return 1
    UNDO_FILE="$candidate"
    backup "Retour arrière enregistré dans : $UNDO_FILE"
  fi
  {
    printf '\n# Ne pas écraser une modification ultérieure.\n' || return 1
    printf 'current=$(systemctl show %q --property=UnitFileState,ActiveState)\n' "$unit" || return 1
    printf '[[ "$current" == *%q* && "$current" == *%q* ]] || { echo %q >&2; exit 1; }\n' \
      'UnitFileState=enabled' 'ActiveState=active' "État de $unit différent de celui attendu après application ; examiner manuellement." || return 1
    printf '\n# %s : activation=%s, état=%s\n' "$unit" "$enabled" "$active" || return 1
    if [[ "$enabled" != enabled ]]; then
      printf 'systemctl disable %q\n' "$unit" || return 1
      if [[ "$enabled" == enabled-runtime ]]; then
        printf 'systemctl enable --runtime %q\n' "$unit" || return 1
      fi
    fi
    if [[ "$active" == active ]]; then
      printf 'systemctl start %q\n' "$unit" || return 1
    else
      printf 'systemctl stop %q\n' "$unit" || return 1
    fi
  } >> "$UNDO_FILE"
}

# ─── Plan et activation ──────────────────────────────────────────────────────
plan_unit() {
  local unit="$1"
  check_deps "$unit" || return 1
  read_state "$unit" || return 1
  show_state 'Avant' "$ENABLED_STATE" "$ACTIVE_STATE"
  if [[ "$ENABLED_STATE" == enabled && "$ACTIVE_STATE" == active ]]; then
    bilan_ignore "$unit : déjà actif et activé."
    info "$unit — déjà activé durablement et actif."
    return 0
  fi
  if [[ "$ENABLED_STATE" == enabled ]]; then
    detail 'Prévu' "$unit — serait démarré (déjà activé durablement)."
  else
    detail 'Prévu' "$unit — serait activé durablement et démarré."
  fi
  PLAN_UNITS+=("$unit")
  PLAN_ENABLED+=("$ENABLED_STATE")
  PLAN_ACTIVE+=("$ACTIVE_STATE")
}

enable_unit() {
  local unit="$1" initial_enabled="$2" initial_active="$3"
  check_deps "$unit" || return 1
  read_state "$unit" || return 1
  if [[ "$ENABLED_STATE" != "$initial_enabled" || "$ACTIVE_STATE" != "$initial_active" ]]; then
    error "$unit — état modifié depuis le plan, relancez le script."
    return 1
  fi
  if ! record_undo "$unit" "$initial_enabled" "$initial_active"; then
    error "$unit — impossible d'enregistrer le retour arrière ; aucune action sur cette unité."
    return 1
  fi
  bilan_debut
  if [[ "$initial_enabled" == enabled ]]; then
    detail 'Action' "Démarrer $unit."
    if ! systemctl start "$unit"; then
      error "$unit — échec du démarrage."
      return 1
    fi
  else
    detail 'Action' "Activer durablement et démarrer $unit."
    if ! systemctl enable --now "$unit"; then
      error "$unit — échec de l'activation/démarrage ; modification partielle possible."
      return 1
    fi
  fi
}

step 2 'Inspecter les unités et présenter le plan'
warn 'Les timers peuvent déclencher leurs tâches dès leur démarrage selon leur configuration.'
unit_number=0
for unit in "${UNITS[@]}"; do
  unit_number=$((unit_number + 1))
  case "$unit" in
    bluetooth.service) description='Bluetooth' ;;
    sshd.service) description='Serveur SSH (OpenSSH)' ;;
    fstrim.timer) description='TRIM périodique des SSD' ;;
    paccache.timer) description='Nettoyage périodique du cache Pacman' ;;
    *) description='Unité systemd' ;;
  esac
  printf '\n%b[%s/%s] %s%b · %s\n' "$BOLD" "$unit_number" "${#UNITS[@]}" "$description" "$RESET" "$unit"
  if ! plan_unit "$unit"; then
    FAILURES=$((FAILURES + 1))
  fi
done

if $DRY_RUN; then
  step 3 'Bilan de la simulation'
elif [[ -n ${PLAN_UNITS[0]:-} ]]; then
  if (( FAILURES > 0 )); then
    warn 'Le plan ne couvre que les unités dont les contrôles ont réussi.'
  fi
  printf 'Appliquer les actions annoncées ? [o/N] '
  if ! IFS= read -r answer; then answer=''; fi
  case "$answer" in
    o|O|oui|OUI) ;;
    *)
      bilan_annule 'Application refusée avant toute modification.'
      if (( FAILURES > 0 )); then exit 1; fi
      exit 0
      ;;
  esac

  bilan_verrou || exit 1
  step 3 'Appliquer et vérifier les unités du plan'
  for index in "${!PLAN_UNITS[@]}"; do
    unit="${PLAN_UNITS[index]}"
    if ! enable_unit "$unit" "${PLAN_ENABLED[index]}" "${PLAN_ACTIVE[index]}"; then
      FAILURES=$((FAILURES + 1))
      continue
    fi
    if ! read_state "$unit"; then
      FAILURES=$((FAILURES + 1))
      continue
    fi
    show_state "$unit" "$ENABLED_STATE" "$ACTIVE_STATE"
    if [[ "$ENABLED_STATE" != enabled || "$ACTIVE_STATE" != active ]]; then
      error "$unit — objectif non atteint : activation=$ENABLED_STATE, état=$ACTIVE_STATE."
      FAILURES=$((FAILURES + 1))
    else
      bilan_action "$unit : actif et activé, état final vérifié."
    fi
  done
elif (( FAILURES == 0 )); then
  bilan_conforme
fi
if ! $DRY_RUN && $WITH_SSH; then
  bilan_note 'Vérifier l’accès SSH depuis un autre poste.'
fi
(( FAILURES == 0 ))
