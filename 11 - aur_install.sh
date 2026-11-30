#!/usr/bin/env bash
# Installation AUR volontaire, depuis un compte normal sur CachyOS.
# Ne jamais sourcer un PKGBUILD : c'est du code qui peut modifier le compte.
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
bilan_init "11 · Paquets AUR" "$@"
export LC_ALL=C

PACKAGES=(
  #t3code-bin
  herdr-bin
  orca-ide-bin
  gitkraken
)
MODE=--dry-run
RUN_DIR=''

fatal() { bilan_erreur "$*"; printf 'Erreur : %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'HELP'
Usage : bash "11 - aur_install.sh" [--dry-run | --install | --list | --help]

Sans option / --dry-run : contrôles locaux en lecture seule et aperçu.
  Aucun réseau, fichier créé, téléchargement, sudo ou installation.
--list : afficher les quatre paquets, même hors de CachyOS.
--install : demander confirmation avant le réseau et les écritures, puis
  afficher les informations AUR et installer chaque paquet après accord.

Prérequis déjà installés : Paru, Pacman, pacman-conf, base-devel, Git,
makepkg et sudo. Le script ne les installe pas.
Préparer séparément une mise à jour complète et une sauvegarde système.
Voir docs/aur-install.md pour la revue et le retour arrière.
HELP
}

confirm() {
  local expected=$1 answer
  printf '\nPour continuer, saisir exactement « %s » : ' "$expected"
  IFS= read -r answer || { bilan_annule 'Confirmation non reçue.'; fatal 'Lecture interrompue ; arrêt.'; }
  [[ "$answer" == "$expected" ]] || { bilan_annule 'Confirmation refusée.'; fatal 'Confirmation refusée ; arrêt.'; }
}

check_target() {
  local tool repos repo names package database
  [[ "$(uname -s)" == Linux ]] || fatal 'Ce contrôle nécessite la machine CachyOS cible.'
  [[ -r /etc/os-release ]] || fatal '/etc/os-release absent.'
  # Lecture de texte seulement : ne pas exécuter /etc/os-release.
  grep -Eq '^ID=(cachyos|"cachyos")$' /etc/os-release || fatal 'CachyOS non détecté.'
  (( EUID != 0 )) || fatal 'Ne pas utiliser sudo pour lancer ce script.'
  command -v paru >/dev/null || fatal 'Commande paru absente. Vérifier le paquet paru dans les dépôts configurés. Voir docs/aur-install.md.'
  for tool in pacman pacman-conf makepkg sudo awk grep mktemp; do
    command -v "$tool" >/dev/null 2>&1 || fatal "Prérequis manquant : $tool (installation séparée nécessaire)."
  done
  pacman -Q base-devel >/dev/null || fatal 'Paquet base-devel absent. Voir les prérequis dans docs/aur-install.md.'
  if ! command -v git >/dev/null || ! pacman -Q git >/dev/null; then
    fatal 'Git indisponible. Vérifier le paquet git avec bash "05 - package_install.sh" --dry-run --groups terminal.'
  fi
  database=$(pacman-conf DBPath) || fatal 'Lecture de DBPath impossible.'
  [[ -n "$database" && -d "$database" ]] || fatal 'Base Pacman absente.'
  [[ ! -e "${database%/}/db.lck" ]] || fatal 'Pacman est occupé ; ne pas supprimer son verrou.'
  repos=$(pacman-conf --repo-list) || fatal 'Lecture des dépôts impossible.'
  [[ -n "$repos" ]] || fatal 'Aucun dépôt configuré.'
  printf '\nDépôts configurés :\n%s\n' "$repos"
  # Une dépendance peut provenir de tout dépôt activé. Refuser les tiers/tests.
  while IFS= read -r repo; do
    case "$repo" in
      core|extra|multilib|cachyos|cachyos-v3|cachyos-v4|cachyos-znver4|\
      cachyos-extra-v3|cachyos-extra-v4|cachyos-core-v3|cachyos-core-v4|\
      cachyos-core-znver4|cachyos-extra-znver4) ;;
      *) fatal "Dépôt non autorisé pour ce script : $repo. Examiner sa provenance séparément." ;;
    esac
  done <<< "$repos"
  # -Sl consulte uniquement les bases locales ; pas de -Sy isolé.
  names=$(pacman -Sl) || fatal 'Lecture des bases synchronisées impossible.'
  [[ -n "$names" ]] || fatal 'Bases synchronisées vides : mettre le système à jour séparément.'
  names=$(awk '{print $2}' <<< "$names")
  for package in "${PACKAGES[@]}"; do
    if grep -Fxq "$package" <<< "$names"; then
      fatal "$package existe dans un dépôt configuré : privilégier celui-ci et revoir la sélection AUR."
    fi
  done
  printf '\nAucun des quatre noms trouvé dans les bases locales.\n'
  printf 'Ces bases peuvent être anciennes ; vérifier aussi https://packages.cachyos.org/\n'
}

# Une configuration Paru neutre évite SkipReview, les outils substitués,
# les MFlags de contournement et les dépôts PKGBUILD personnels.
# PARU_CONF est une variable documentée de Paru ; --config vise Pacman.
run_paru() { PARU_CONF=/dev/null paru "$@"; }

finish() {
  local result=$?
  trap - EXIT
  if [[ -n "$RUN_DIR" ]]; then
    if ! pacman -Q > "$RUN_DIR/paquets-apres.txt"; then
      bilan_erreur 'Inventaire final incomplet.'
      result=1
    fi
    bilan_note 'Le dossier de suivi temporaire ne remplace pas une sauvegarde système.'
    if (( result != 0 )); then
      bilan_note 'Le script ne désinstalle pas les paquets déjà traités.'
    fi
  fi
  bilan_print "$result"
  exit "$result"
}

(( $# <= 1 )) || fatal 'Une seule option est acceptée ; voir --help.'
if (( $# == 1 )); then MODE=$1; fi
case "$MODE" in
  --help|-h) usage; exit 0 ;;
  --list) printf '%s\n' "${PACKAGES[@]}"; exit 0 ;;
  --dry-run|--install) ;;
  *) fatal "Option inconnue : $MODE ; voir --help." ;;
esac

printf 'CachyOS · Paquets AUR\n'
if [[ "$MODE" == --dry-run ]]; then
  printf '  [Simulation] Lancer sans sudo. Aucun sudo nécessaire et aucune modification appliquée.\n'
else
  printf '  [Privilèges] Lancer sans sudo. Paru/Pacman utilisera sudo après confirmation pour installer les paquets et leurs dépendances.\n'
fi
printf 'Paquets AUR prévus :\n'
printf '  %s\n' "${PACKAGES[@]}"
check_target
cat <<'PLAN'

L'installation contactera l'AUR et les serveurs des sources, téléchargera les
recettes et les logiciels, puis pourra installer des dépendances et des paquets
avec sudo via Paru/Pacman. Les recettes s'exécutent avec les droits du compte ;
les scripts d'installation et les hooks Pacman peuvent s'exécuter comme root.
Les paquets -bin contiennent des binaires précompilés à évaluer eux aussi.

Avant de continuer : vérifier le catalogue CachyOS, terminer une mise à jour
complète du système et disposer d'une sauvegarde ou d'un instantané restaurable.
Aucune mise à jour système ni sauvegarde complète n'est effectuée ici.

Pour chaque paquet ET ses dépendances AUR, examiner :
  - mainteneur, dates, signalement obsolète, commentaires et historique AUR ;
  - PKGBUILD, fichiers .install, patchs et autres fichiers de la recette ;
  - domaines des sources et correspondance avec le site de l'éditeur ;
  - sommes de contrôle, entrées SKIP et signatures PGP si disponibles ;
  - commandes exécutées et modifications hors des répertoires de construction.
Une somme correcte n'établit pas la fiabilité du logiciel ou du mainteneur.
Ne pas accepter une clé inconnue ou un conflit sans comprendre sa provenance.
Refuser dans Paru ou interrompre avec Ctrl+C en cas de doute.
PLAN

if [[ "$MODE" == --dry-run ]]; then
  printf '\nAperçu terminé. Aucun accès AUR ni contrôle des recettes effectué.\n'
  printf 'Installation volontaire : bash "11 - aur_install.sh" --install\n'
  exit 0
fi

[[ -t 0 && -t 1 ]] || fatal 'Un terminal interactif est obligatoire.'
confirm 'DEPOTS VERIFIES, SYSTEME A JOUR ET SAUVEGARDE PRETE'
# Nouvelle lecture après l'attente et avant la première écriture.
check_target
bilan_verrou || exit 1
umask 077
RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/cachyos-aur.XXXXXXXX") || fatal 'Création du dossier de suivi impossible.'
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
printf 'Dossier de suivi : %s\n' "$RUN_DIR"
pacman -Q > "$RUN_DIR/paquets-avant.txt"
pacman -Qqe > "$RUN_DIR/explicites-avant.txt"
pacman-conf > "$RUN_DIR/pacman-conf-avant.txt"
printf '%s\n' "${PACKAGES[@]}" > "$RUN_DIR/cibles.txt"

# Résoudre tous les noms avant de commencer la première installation.
# Les informations ne sont pas une analyse de sécurité et peuvent évoluer.
for package in "${PACKAGES[@]}"; do
  printf '\nInformations AUR : %s\n' "$package"
  if ! run_paru -Si --aur "$package" > "$RUN_DIR/$package-info.txt"; then
    fatal "Informations AUR indisponibles pour $package ; aucune installation commencée."
  fi
  cat "$RUN_DIR/$package-info.txt"
done

for package in "${PACKAGES[@]}"; do
  printf '\nPage à examiner : https://aur.archlinux.org/packages/%s\n' "$package"
  printf 'Paru présentera ensuite les recettes et la transaction avec ses confirmations.\n'
  confirm "EXAMINER $package"
  check_target
  # Dossier neuf : éviter une ancienne recette modifiée ou déjà approuvée.
  # --review impose la revue ; --confirm garde les questions de Pacman.
  # Aucun --skipchecksums, --skippgpcheck, --noconfirm ou --overwrite.
  before_state=$(pacman -Q "$package" 2>/dev/null) || before_state=''
  bilan_debut
  if ! run_paru -S --aur --needed --review --confirm --noremovemake \
      --clonedir "$RUN_DIR/build-$package" "$package"; then
    fatal "Échec ou refus pour $package ; arrêt du lot, sans retour arrière automatique."
  fi
  after_state=$(pacman -Q "$package") || fatal "$package absent après le retour de Paru."
  printf '%s\n' "$after_state"
  if [[ "$before_state" == "$after_state" ]]; then
    bilan_ignore "$package : version déjà présente ($after_state)."
  else
    bilan_action "$package : présence finale vérifiée ($after_state)."
  fi
done
BILAN_TOTAUX="${#PACKAGES[@]} paquets AUR présents."
bilan_note 'La présence des paquets ne garantit pas leur sécurité.'
