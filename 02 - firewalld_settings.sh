#!/usr/bin/env bash
# Gérer UFW ou firewalld, ou configurer les règles d'un firewalld déjà actif.
set -Eeuo pipefail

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
bilan_init "02 · Pare-feu" "$@"
DRY_RUN=false
DEFAULT_ZONE=
ALLOWED_SERVICES=()
SERVICES_ARG=''
SESSION=''
ROLLBACK_READY=false
CONFIG_DIR=/etc/firewalld
UFW_DIR=/etc/ufw
REPORT=()

bilan_couleurs 1

info()  { printf '  %b%-12s%b %s\n' "$BOLD" 'Info' "$RESET" "$*"; }
ok()    { printf '  %b[OK]%b %s\n' "$GREEN" "$RESET" "$*"; }
warn()  { printf '  %b[Attention]%b %s\n' "$YELLOW" "$RESET" "$*"; }
error() { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$*" >&2; }
fatal() { error "$*"; exit 1; }
dry()   { printf '  %b[Simulation]%b %s\n' "$CYAN" "$RESET" "$*"; }
step()  { BILAN_ETAPE="$*"; printf '\n%b── %s/4  %s%b\n' "$CYAN" "$1" "$2" "$RESET"; }


usage() {
  cat <<'HELP'
Usage : bash "02 - firewalld_settings.sh" [--dry-run]
        bash "02 - firewalld_settings.sh" --services ssh,samba|ssh|samba|none [options]
  --zone ZONE    Zone par défaut à définir (home par défaut).
  --services LISTE  Configure les règles d’un firewalld déjà actif.
  --dry-run      Lire et présenter le plan sans écriture ni élévation.
  --help, -h     Afficher cette aide.

Sans --services, le menu détecte UFW et firewalld et propose de gérer
leur état et leurs interfaces graphiques. Avec --services,
les règles sont ajoutées aux configurations active et permanente,
sans rechargement global. La valeur none conserve les règles existantes.
Une confirmation précède chaque plan de modifications. L’installation
d’une interface graphique ne démarre aucun pare-feu via ce script.
Lancer avec sudo bash pour appliquer les changements retenus.
HELP
}
while (( $# > 0 )); do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --dry-run) DRY_RUN=true; shift ;;
    --zone|--services)
      [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || fatal "Valeur manquante : $1"
      case "$1" in
        --zone) DEFAULT_ZONE="$2" ;;
        --services) [[ -z "$SERVICES_ARG" ]] || fatal '--services répété.'; SERVICES_ARG="$2" ;;
      esac
      shift 2 ;;
    *) fatal "Option inconnue : $1" ;;
  esac
done
if [[ -z "$SERVICES_ARG" ]]; then
  [[ -z "$DEFAULT_ZONE" ]] || fatal '--zone exige --services.'
  [[ -t 0 ]] || fatal 'Ouvrir le menu dans un terminal ou indiquer --services.'
elif [[ "$SERVICES_ARG" != none ]]; then
  [[ "$SERVICES_ARG" != ,* && "$SERVICES_ARG" != *, && "$SERVICES_ARG" != *,,* ]] || fatal 'Liste de services mal formée.'
  IFS=, read -r -a ALLOWED_SERVICES <<< "$SERVICES_ARG"
  seen=' '
  for service in ${ALLOWED_SERVICES[@]+"${ALLOWED_SERVICES[@]}"}; do
    [[ "$service" == ssh || "$service" == samba ]] || fatal "Service non pris en charge : $service"
    [[ "$seen" != *" $service "* ]] || fatal "Service dupliqué : $service"
    seen+="$service "
  done
fi
DEFAULT_ZONE=${DEFAULT_ZONE:-home}
[[ "$DEFAULT_ZONE" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] || fatal 'Nom de zone invalide.'

has_property() { [[ $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]; }

unit_value() {
  local key value
  while IFS='=' read -r key value; do
    if [[ "$key" == "$2" ]]; then printf '%s' "$value"; return; fi
  done <<< "$1"
  printf 'inconnu'
}

detect_firewalls() {
  local output
  FIREWALLD_UNIT=$(systemctl show firewalld.service --property=LoadState,ActiveState,UnitFileState) ||
    fatal 'Lecture de firewalld.service impossible.'
  UFW_UNIT=$(systemctl show ufw.service --property=LoadState,ActiveState,UnitFileState) ||
    fatal 'Lecture de ufw.service impossible.'
  UFW_RULES='commande absente'
  if command -v ufw >/dev/null; then
    UFW_RULES='indéterminé'
    if output=$(LC_ALL=C ufw status 2>/dev/null); then
      case "${output%%$'\n'*}" in
        'Status: active') UFW_RULES=actif ;;
        'Status: inactive') UFW_RULES=inactif ;;
      esac
    fi
  fi
}

state_badge() {
  local value="$1" color="$YELLOW"
  case "$value" in
    active|actif) color="$GREEN" ;;
    enabled) color="$BLUE" ;;
    failed|masked|masked-runtime) color="$STATE_RED" ;;
  esac
  printf '%b[%s]%b' "$color" "$value" "$RESET"
}

describe_firewalls() {
  local unit name state
  for name in firewalld ufw; do
    if [[ "$name" == firewalld ]]; then unit="$FIREWALLD_UNIT"; else unit="$UFW_UNIT"; fi
    if has_property "$unit" 'LoadState=not-found'; then
      state=$(state_badge 'unité absente')
    else
      state="service $(state_badge "$(unit_value "$unit" ActiveState)") · démarrage $(state_badge "$(unit_value "$unit" UnitFileState)")"
    fi
    if [[ "$name" == ufw ]]; then state="$state · règles UFW $(state_badge "$UFW_RULES")"; fi
    printf '%s\n' "$name — $state"
  done
}

select_disable_target() {
  local name="$1"
  if [[ "$name" == ufw ]]; then
    TARGET_STATE="$UFW_UNIT"
    [[ "$UFW_RULES" == actif || "$UFW_RULES" == inactif ]] ||
      fatal 'État des règles UFW indisponible. Vérifiez l’installation et utilisez un accès local avec les droits nécessaires.'
  else
    TARGET_STATE="$FIREWALLD_UNIT"
  fi
  TARGET_ACTIVE=$(unit_value "$TARGET_STATE" ActiveState)
  TARGET_BOOT=$(unit_value "$TARGET_STATE" UnitFileState)
  if [[ "$name" == ufw ]] && has_property "$TARGET_STATE" 'LoadState=not-found'; then
    TARGET_ACTIVE=inactive TARGET_BOOT=disabled
  else
    [[ "$name" == firewalld ]] && has_property "$TARGET_STATE" 'LoadState=not-found' &&
      fatal 'firewalld.service est absent.'
    case "$TARGET_ACTIVE" in active|inactive|failed) ;; *) fatal "État instable ou inconnu pour $name : $TARGET_ACTIVE." ;; esac
    case "$TARGET_BOOT" in
      enabled|enabled-runtime|disabled|masked|masked-runtime) ;;
      *) fatal "État de démarrage non pris en charge pour $name : $TARGET_BOOT." ;;
    esac
  fi
  if [[ "$name" == ufw && ! -f "$UFW_DIR/ufw.conf" ]]; then
    fatal "Configuration UFW introuvable : $UFW_DIR/ufw.conf."
  fi
}

preview_action() {
  local command
  printf -v command '%q ' "$@"
  if $DRY_RUN; then dry "${command% }"; else printf '  %b[Action]%b %s\n' "$CYAN" "$RESET" "${command% }"; fi
}

perform_action() {
  local command
  printf -v command '%q ' "$@"
  bilan_debut
  info "Exécution : ${command% }"
  if "$@"; then
    bilan_action "Commande terminée : ${command% }"
    ok "Commande réussie : ${command% }"
  else
    fatal "La commande a échoué : ${command% }"
  fi
}

disable_commands() {
  local action="$1" name="$2"
  if [[ "$TARGET_BOOT" == enabled ]]; then
    "$action" systemctl disable "$name.service"
  elif [[ "$TARGET_BOOT" == enabled-runtime ]]; then
    "$action" systemctl --runtime disable "$name.service"
  fi
  if [[ "$TARGET_ACTIVE" == active ]]; then
    "$action" systemctl stop "$name.service"
  fi
  if [[ "$name" == ufw ]]; then "$action" ufw disable; fi
}

backup_before_disable() {
  local name="$1" config="$CONFIG_DIR" undo
  if [[ "$name" == ufw ]]; then config="$UFW_DIR"; fi
  umask 077
  SESSION=$(mktemp -d /var/tmp/cachyos-firewall.XXXXXXXX)
  printf '%s\n' "$TARGET_STATE" > "$SESSION/etat-systemd.txt"
  if [[ -d "$config" ]]; then cp -a -- "$config" "$SESSION/configuration"; fi
  if [[ "$name" == ufw ]]; then
    if [[ -f /etc/default/ufw ]]; then cp -a -- /etc/default/ufw "$SESSION/ufw-default"; fi
    LC_ALL=C ufw status verbose > "$SESSION/etat-ufw.txt"
  elif [[ "$TARGET_ACTIVE" == active ]]; then
    firewall-cmd --list-all-zones > "$SESSION/zones-actives.txt"
  fi
  undo="$SESSION/restaurer.sh"
  {
    printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
      '# À examiner depuis un accès local avant toute autre modification du pare-feu.' \
      '# Les règles temporaires de firewalld peuvent nécessiter une restauration manuelle.' \
      '[[ $EUID -eq 0 ]] || { echo "sudo requis" >&2; exit 1; }'
    if [[ "$name" == ufw ]]; then
      if [[ "$UFW_RULES" == actif ]]; then printf '%s\n' 'ufw --force enable'; fi
      printf 'cp -a -- %q %q\n' "$SESSION/configuration/ufw.conf" "$UFW_DIR/ufw.conf"
    fi
    case "$TARGET_BOOT" in
      enabled) printf 'systemctl enable %q\n' "$name.service" ;;
      enabled-runtime) printf 'systemctl --runtime enable %q\n' "$name.service" ;;
    esac
    if [[ "$TARGET_ACTIVE" == active ]]; then printf 'systemctl start %q\n' "$name.service"; fi
  } > "$undo"
  printf '  %b[Sauvegarde]%b %s\n' "$VIOLET" "$RESET" "$SESSION"
}

run_interactive() {
  local target='' gui='' answer output before before_target before_ufw after_target
  step 1 'Détecter les pare-feu'
  detect_firewalls
  before=$(describe_firewalls)
  while IFS= read -r answer; do info "$answer"; done <<< "$before"
  if [[ "$UFW_RULES" == indéterminé ]]; then
    warn 'Le statut des règles UFW peut nécessiter les droits root, même en simulation.'
  fi
  step 2 'Choisir la désactivation et l’interface graphique'
  printf '%s\n' '  0  Garder les deux états actuels' '  1  Désactiver UFW' '  2  Désactiver firewalld'
  printf '%bPare-feu à désactiver [0] :%b ' "$BOLD" "$RESET"
  IFS= read -r answer || fatal 'Choix du pare-feu non reçu.'
  case "$answer" in
    ''|0) ;;
    1) target=ufw ;;
    2) target=firewalld ;;
    *) fatal 'Choisissez 0, 1 ou 2 pour le pare-feu.' ;;
  esac
  printf '%s\n' '  0  Passer cette étape' '  1  Gufw (UFW)' '  2  Firewall Config (firewalld)'
  printf '%bInterface à installer [0] :%b ' "$BOLD" "$RESET"
  IFS= read -r answer || fatal 'Choix de l’interface non reçu.'
  case "$answer" in
    ''|0) ;;
    1) gui=gufw ;;
    2) gui=firewall-config ;;
    *) fatal 'Choisissez 0, 1 ou 2 pour l’interface.' ;;
  esac

  step 3 'Examiner le plan et appliquer les choix'
  if [[ -n "$gui" ]]; then
    command -v pacman >/dev/null || fatal 'Commande absente : pacman.'
    if pacman -Q "$gui" >/dev/null 2>&1; then
      REPORT+=("$gui est déjà installé.")
      printf '  %b[Déjà installé]%b %s\n' "$BLUE" "$RESET" "$gui"
      gui=''
    else
      pacman -Si "$gui" >/dev/null || fatal "Paquet introuvable dans les dépôts configurés : $gui."
      verifier_depots_stables || fatal 'Dépôts refusés pour la transaction native.'
      GUI_PLAN="$CACHYOS_REPOS|$CACHYOS_PACMAN_CONFIG"
      GUI_TARGET=$(pacman -Sl | awk -v p="$gui" '$2 == p && !found {print $1 "/" $2; found=1}')
      [[ -n "$GUI_TARGET" ]] || fatal "Paquet absent des bases locales : $gui"
      info 'L’installation de l’interface comprend une mise à jour système complète, avec les confirmations Pacman.'
      preview_action pacman -Syu --needed -- "$GUI_TARGET"
    fi
  fi
  if [[ -n "$target" ]]; then
    select_disable_target "$target"
    before_target="$TARGET_STATE"
    before_ufw="$UFW_RULES"
    if [[ "$target" == firewalld && "$TARGET_ACTIVE" != active &&
          "$TARGET_BOOT" != enabled && "$TARGET_BOOT" != enabled-runtime ]]; then
      REPORT+=('firewalld est déjà arrêté et désactivé au démarrage.')
      target=''
    fi
  fi
  if [[ -n "$target" ]]; then
    if [[ "$target" == firewalld && "$TARGET_ACTIVE" == active ]]; then
      command -v firewall-cmd >/dev/null || fatal 'Commande absente : firewall-cmd, fournie par le paquet firewalld. Voir docs/firewalld.md.'
      warn 'L’arrêt de firewalld peut faire perdre ses règles temporaires.'
    fi
    if [[ "$target" == firewalld ]]; then
      warn 'Un autre service peut relancer firewalld à la demande après sa désactivation.'
      info 'Avec CleanupOnExit=no, les règles firewalld peuvent rester chargées après l’arrêt.'
    fi
    warn 'L’arrêt peut interrompre des connexions ou laisser la machine sans l’un de ces pare-feu actifs. Utilisez un accès local.'
    info "Sauvegarde de $target sous /var/tmp avant sa désactivation."
    disable_commands preview_action "$target"
  fi
  if [[ -z "$target" && -z "$gui" ]]; then
    bilan_ignore 'Aucune modification demandée.'
  elif ! $DRY_RUN; then
    [[ $EUID -eq 0 ]] || fatal 'Application avec sudo requise ; examinez d’abord --dry-run.'
    printf '%bAutoriser les actions annoncées ? [o/N]%b ' "$BOLD" "$RESET"
    IFS= read -r answer || fatal 'Confirmation non reçue.'
    case "$answer" in
      o|O|oui|OUI) ;;
      *) bilan_annule 'Modifications du pare-feu refusées.'; return 0 ;;
    esac
    bilan_verrou || exit 1
    detect_firewalls
    [[ "$(describe_firewalls)" == "$before" ]] || fatal 'État modifié depuis l’aperçu ; relancez le script.'
    if [[ -n "$gui" ]]; then
      verifier_depots_stables || fatal 'Dépôts modifiés ou refusés.'
      [[ "$GUI_PLAN" == "$CACHYOS_REPOS|$CACHYOS_PACMAN_CONFIG" ]] || fatal 'Configuration Pacman modifiée depuis le plan.'
      current_gui=$(pacman -Sl | awk -v p="$gui" '$2 == p && !found {print $1 "/" $2; found=1}')
      [[ "$current_gui" == "$GUI_TARGET" ]] || fatal 'Provenance du paquet modifiée depuis le plan.'
      PACKAGE_SNAPSHOT=$(mktemp -d /var/tmp/cachyos-firewall-paquets.XXXXXXXX)
      chmod 700 "$PACKAGE_SNAPSHOT"
      pacman -Q > "$PACKAGE_SNAPSHOT/paquets-avant.txt"
      bilan_note "Inventaires Pacman : $PACKAGE_SNAPSHOT"
      perform_action pacman -Syu --needed -- "$GUI_TARGET"
      pacman -Q > "$PACKAGE_SNAPSHOT/paquets-apres.txt"
      pacman -Q "$gui" >/dev/null || fatal "Installation de $gui non confirmée."
      ok "Interface installée et vérifiée : $gui"
    fi
    if [[ -n "$target" ]]; then
      detect_firewalls
      select_disable_target "$target"
      [[ "$TARGET_STATE" == "$before_target" ]] || fatal "État de $target modifié depuis l’aperçu."
      if [[ "$target" == ufw ]]; then
        [[ "$UFW_RULES" == "$before_ufw" ]] || fatal 'État des règles UFW modifié depuis l’aperçu.'
      fi
      backup_before_disable "$target"
      disable_commands perform_action "$target"
      detect_firewalls
      select_disable_target "$target"
      after_target="$TARGET_ACTIVE/$TARGET_BOOT"
      case "$after_target" in
        inactive/disabled|inactive/masked|inactive/masked-runtime|failed/disabled|failed/masked|failed/masked-runtime) ;;
        *) fatal "Désactivation de $target non confirmée : $after_target." ;;
      esac
      if [[ "$target" == ufw ]]; then
        [[ "$UFW_RULES" == inactif ]] || fatal 'Arrêt des règles UFW non confirmé.'
      fi
      REPORT+=("Désactivation vérifiée pour $target : service=$TARGET_ACTIVE, démarrage=$TARGET_BOOT.")
    else
      detect_firewalls
    fi
  fi
  REPORT+=('Dernier état observé des pare-feu')
  output=$(describe_firewalls)
  while IFS= read -r answer; do REPORT+=("$answer"); done <<< "$output"
}

trap 'bilan_print "$?"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%bCachyOS · Pare-feu%b\n' "$BOLD" "$RESET"
if $DRY_RUN; then
  dry 'Aucun sudo nécessaire et aucune modification appliquée.'
else
  warn 'Lancer avec sudo bash pour modifier le pare-feu ou installer une interface graphique.'
fi
cachyos_require || exit 1
command -v systemctl >/dev/null || fatal 'Commande absente : systemctl.'
if [[ -z "$SERVICES_ARG" ]]; then
  run_interactive
  exit 0
fi

step 1 'Vérifier les prérequis firewalld'
command -v firewall-cmd >/dev/null ||
  fatal 'Commande absente : firewall-cmd, fournie par le paquet firewalld. Voir docs/firewalld.md.'
read_units() {
  local fw ufw
  fw=$(systemctl show firewalld.service --property=LoadState,ActiveState) || fatal 'Lecture de firewalld impossible.'
  has_property "$fw" 'LoadState=loaded' && has_property "$fw" 'ActiveState=active' || fatal 'Firewalld doit déjà être actif. Son démarrage ou une migration réseau demande une action distincte.'
  ufw=$(systemctl show ufw.service --property=LoadState,ActiveState,UnitFileState) || fatal 'Lecture de UFW impossible.'
  if ! has_property "$ufw" 'LoadState=not-found'; then
    has_property "$ufw" 'ActiveState=inactive' && { has_property "$ufw" 'UnitFileState=disabled' || has_property "$ufw" 'UnitFileState=masked'; } \
      || fatal 'UFW actif, activé ou dans un état non pris en charge : migration distincte requise. Aucun arrêt ni retrait automatique.'
  fi
  UNIT_STATE="$fw|$ufw"
}
# -query-service : 0 = présent, 1 = absent ; les autres codes sont des erreurs.
query_service() {
  local status=0
  firewall-cmd "$@" >/dev/null || status=$?
  case "$status" in 0|1) printf '%s' "$status" ;; *) fatal "Lecture des règles impossible (code $status)." ;; esac
}
read_plan() {
  local zones service scope exists state
  read_units
  firewall-cmd --state >/dev/null || fatal 'Firewalld ne répond pas correctement.'
  zones=$(firewall-cmd --get-zones) || fatal 'Lecture des zones impossible.'
  zones=${zones//$'\n'/ }
  [[ " $zones " == *" $DEFAULT_ZONE "* ]] || fatal "Zone inexistante : $DEFAULT_ZONE"
  OLD_ZONE=$(firewall-cmd --get-default-zone) || fatal 'Lecture de la zone par défaut impossible.'
  [[ "$OLD_ZONE" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] || fatal 'Zone initiale invalide.'
  PLAN="$UNIT_STATE|$OLD_ZONE|$DEFAULT_ZONE"
  MISSING_RUNTIME=(); MISSING_PERMANENT=()
  for service in ${ALLOWED_SERVICES[@]+"${ALLOWED_SERVICES[@]}"}; do
    state=$(query_service --zone="$DEFAULT_ZONE" --query-service="$service") || exit 1
    PLAN+="|$service:runtime:$state"
    if [[ "$state" == 1 ]]; then MISSING_RUNTIME+=("$service"); fi
    state=$(query_service --permanent --zone="$DEFAULT_ZONE" --query-service="$service") || exit 1
    PLAN+="|$service:permanent:$state"
    if [[ "$state" == 1 ]]; then MISSING_PERMANENT+=("$service"); fi
  done
}
read_plan
step 2 'Présenter le plan firewalld'
info "Zone : $OLD_ZONE -> $DEFAULT_ZONE ; services à ajouter si absents : $SERVICES_ARG."
info 'Les ouvertures concernent toute la zone. Les affectations explicites des interfaces restent inchangées.'
info 'Les serveurs SSH et Samba ne sont ni installés ni démarrés.'
if $DRY_RUN; then
  step 3 'Simuler les changements'
  for service in ${MISSING_PERMANENT[@]+"${MISSING_PERMANENT[@]}"}; do preview_action firewall-cmd --permanent --zone="$DEFAULT_ZONE" --add-service="$service"; done
  for service in ${MISSING_RUNTIME[@]+"${MISSING_RUNTIME[@]}"}; do preview_action firewall-cmd --zone="$DEFAULT_ZONE" --add-service="$service"; done
  if [[ "$OLD_ZONE" != "$DEFAULT_ZONE" ]]; then preview_action firewall-cmd --set-default-zone="$DEFAULT_ZONE"; fi
  exit 0
fi
[[ $EUID -eq 0 ]] || fatal 'Application avec sudo requise ; examiner d’abord --dry-run.'
if [[ "$OLD_ZONE" == "$DEFAULT_ZONE" && ${#MISSING_RUNTIME[@]} -eq 0 && ${#MISSING_PERMANENT[@]} -eq 0 ]]; then
  bilan_conforme
  bilan_ignore 'Zone et règles déjà conformes.'
  exit 0
fi
step 3 'Sauvegarder et appliquer les règles'
for cmd in mktemp chmod cp bash; do command -v "$cmd" >/dev/null || fatal "Commande absente : $cmd"; done
info 'Une modification de zone peut interrompre une connexion. Prévoir un accès local.'
info 'Sauvegarde sous /var/tmp ; retour arrière ciblé avant toute autre modification volontaire.'
printf 'Autoriser la sauvegarde puis les modifications annoncées ? [o/N] '
IFS= read -r answer || fatal 'Confirmation non reçue.'
case "$answer" in o|O|oui|OUI) ;; *) bilan_annule 'Modifications du pare-feu refusées.'; exit 0 ;; esac
bilan_verrou || exit 1
APPROVED_PLAN="$PLAN"
read_plan
[[ "$PLAN" == "$APPROVED_PLAN" ]] || fatal 'État modifié depuis l’aperçu ; relancer.'
umask 077
SESSION=$(mktemp -d /var/tmp/cachyos-firewall.XXXXXXXX)
chmod 700 "$SESSION"
# Copie de référence et inventaires : le retour arrière automatique reste ciblé,
# sans reload qui effacerait les autres règles temporaires.
if [[ -e "$CONFIG_DIR" ]]; then cp -a -- "$CONFIG_DIR" "$SESSION/configuration"; fi
firewall-cmd --list-all-zones > "$SESSION/zones-actives.txt"
firewall-cmd --permanent --list-all-zones > "$SESSION/zones-permanentes.txt"
UNDO="$SESSION/restaurer.sh"
{
  printf '%s\n' '#!/usr/bin/env bash' 'set -uo pipefail' \
    '# À utiliser avant toute autre modification volontaire du pare-feu.' \
    '[[ $EUID -eq 0 ]] || { echo "sudo requis" >&2; exit 1; }' \
    'status=0'
  if [[ "$OLD_ZONE" != "$DEFAULT_ZONE" ]]; then
    printf 'firewall-cmd --set-default-zone=%q || status=1\n' "$OLD_ZONE"
  fi
  for service in ${MISSING_RUNTIME[@]+"${MISSING_RUNTIME[@]}"}; do
    printf 'firewall-cmd --zone=%q --remove-service=%q || status=1\n' "$DEFAULT_ZONE" "$service"
  done
  for service in ${MISSING_PERMANENT[@]+"${MISSING_PERMANENT[@]}"}; do
    printf 'firewall-cmd --permanent --zone=%q --remove-service=%q || status=1\n' "$DEFAULT_ZONE" "$service"
  done
  printf '%s\n' 'exit "$status"'
} > "$UNDO"
rollback_on_exit() {
  local status=$?
  trap - EXIT INT TERM
  if (( status != 0 )) && $ROLLBACK_READY; then
    info "Échec : tentative de retour arrière ; sauvegarde conservée : $SESSION"
    if bash "$UNDO"; then
      BILAN_RETOUR_ARRIERE=true
      bilan_note 'Retour arrière ciblé exécuté après l’échec ; vérifier l’état réseau.'
    else
      REPORT+=("Retour arrière incomplet. Examiner $UNDO depuis un accès local.")
    fi
  fi
  bilan_print "$status"
  exit "$status"
}
trap rollback_on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
ROLLBACK_READY=true
info "Sauvegarde : $SESSION ; retour arrière : sudo bash \"$UNDO\""
for service in ${MISSING_PERMANENT[@]+"${MISSING_PERMANENT[@]}"}; do
  perform_action firewall-cmd --permanent --zone="$DEFAULT_ZONE" --add-service="$service"
done
for service in ${MISSING_RUNTIME[@]+"${MISSING_RUNTIME[@]}"}; do
  perform_action firewall-cmd --zone="$DEFAULT_ZONE" --add-service="$service"
done
# Ouvrir les services avant de basculer la zone par défaut.
if [[ "$OLD_ZONE" != "$DEFAULT_ZONE" ]]; then perform_action firewall-cmd --set-default-zone="$DEFAULT_ZONE"; fi
read_plan
[[ "$OLD_ZONE" == "$DEFAULT_ZONE" && ${#MISSING_RUNTIME[@]} -eq 0 && ${#MISSING_PERMANENT[@]} -eq 0 ]] || fatal 'Configuration finale non confirmée.'
ROLLBACK_READY=false
bilan_note "Accès SSH/Samba à valider sur le réseau pour la zone $DEFAULT_ZONE."
REPORT+=("Zone $DEFAULT_ZONE et règles sélectionnées vérifiées.")
