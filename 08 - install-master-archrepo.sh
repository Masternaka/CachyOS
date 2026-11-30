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
bilan_init "08 · Dépôt master-archrepo" "$@"
DRY_RUN=true
APPLY=false
fingerprint=''
repo=master-archrepo
base=https://masternaka.github.io/master-archrepo
server="$base/x86_64"
config=/etc/pacman.conf
SNAPSHOT=''
candidate=''

bilan_couleurs 1
fail() { bilan_erreur "$*"; printf '  [Échec] %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage : bash "08 - install-master-archrepo.sh" [--dry-run | --apply] EMPREINTE_VERIFIEE

Sans --apply : aperçu local sans écriture, réseau, téléchargement ni sudo.
--apply : lancer avec sudo ; taper APPLIQUER après examen du plan.
Fournir l’empreinte primaire OpenPGP complète vérifiée auprès du mainteneur.
Les paquets du dépôt ne sont pas installés par ce script.

L’application télécharge la clé et la base signée, vérifie leur correspondance,
sauvegarde la configuration et le trousseau Pacman, puis ajoute la confiance
et la section du dépôt. Un échec conserve la sauvegarde et ses instructions.
HELP
}
explicit_mode=''
while (( $# > 0 )); do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --dry-run|--apply)
            [[ -z "$explicit_mode" ]] || fail 'Choisir un seul mode.'
            explicit_mode="$1"
            if [[ "$1" == --apply ]]; then APPLY=true; DRY_RUN=false; fi ;;
        -*) fail "Option inconnue : $1" ;;
        *) [[ -z "$fingerprint" ]] || fail 'Une seule empreinte est attendue.'; fingerprint="$1" ;;
    esac
    shift
done
if $DRY_RUN; then
    BILAN_SIMULATION=true
    printf 'Simulation : aucun sudo nécessaire, aucune écriture ni requête réseau.\n'
else
    printf 'Privilèges : sudo requis pour la sauvegarde et la confiance Pacman.\n'
fi
[[ "$fingerprint" =~ ^([A-Fa-f0-9]{40}|[A-Fa-f0-9]{64})$ ]] || fail 'Empreinte complète requise ; voir --help.'
fingerprint=$(printf '%s' "$fingerprint" | tr '[:lower:]' '[:upper:]')
cachyos_require || exit 1
[[ "$(uname -sm)" == 'Linux x86_64' ]] || fail 'Ce script exige Linux x86_64.'
command -v pacman-conf >/dev/null || fail 'pacman-conf est requis.'
[[ -f "$config" && ! -L "$config" ]] || fail "Configuration non régulière : $config"
repos=$(pacman-conf --config "$config" --repo-list) || fail 'Lecture des dépôts impossible.'
if grep -Fxq "$repo" <<< "$repos"; then
    actual_server=$(pacman-conf --config "$config" --repo "$repo" Server) || fail 'Lecture du serveur impossible.'
    [[ "$actual_server" == "$server" ]] || fail 'Un dépôt du même nom utilise un autre serveur.'
fi
approved=$(cksum -- "$config") || fail 'Empreinte de la configuration impossible.'
printf '\nPlan :\n  Clé primaire : %s\n  Dépôt : %s\n  Configuration : %s\n' "$fingerprint" "$server" "$config"
printf '  Ajouter et signer localement cette clé après vérification de la base.\n'
printf '  Sauvegarder le trousseau et pacman.conf avant leur modification.\n'
printf '  Aucun paquet installé ; la clé pourra autoriser les signatures de ce dépôt.\n'
printf '  L’aperçu local ne vérifie pas la disponibilité distante ni les signatures.\n'
if $DRY_RUN; then exit 0; fi
[[ $EUID -eq 0 ]] || fail 'Lancer --apply avec sudo, après examen de --dry-run.'
[[ -t 0 && -t 1 ]] || fail 'Un terminal interactif est requis.'
for tool in curl gpg gpgv pacman-key awk grep mktemp cp cmp mv rm tar cksum flock; do
    command -v "$tool" >/dev/null || fail "Commande requise absente : $tool"
done
printf 'Taper APPLIQUER pour autoriser ces téléchargements et modifications : '
IFS= read -r answer || fail 'Confirmation non reçue.'
if [[ "$answer" != APPLIQUER ]]; then bilan_annule 'Ajout du dépôt refusé.'; exit 0; fi
bilan_verrou || exit 1
[[ "$(cksum -- "$config")" == "$approved" ]] || fail 'Configuration modifiée depuis le plan.'
umask 077
SNAPSHOT=$(mktemp -d /var/tmp/cachyos-master-archrepo.XXXXXXXX) || fail 'Création de la sauvegarde impossible.'
chmod 700 "$SNAPSHOT"
printf 'Sauvegarde conservée : %s\n' "$SNAPSHOT"
cleanup() {
    local result=$?
    trap - EXIT
    if [[ -n "$candidate" ]]; then rm -f -- "$candidate" || result=1; fi
    if (( result != 0 )); then bilan_avertissement "Opération incomplète ; examiner $SNAPSHOT avant toute reprise."; fi
    bilan_note "Sauvegarde et récupération : $SNAPSHOT"
    bilan_print "$result"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cp -a -- "$config" "$SNAPSHOT/pacman.conf.avant"
cat > "$SNAPSHOT/RETOUR-ARRIERE.txt" <<'UNDO'
Une erreur peut laisser la clé importée ou signée sans la section du dépôt.
Les fichiers téléchargés et le diagnostic sont conservés dans cette sauvegarde.

Pour pacman.conf : comparer le fichier actuel à pacman.conf.avant et à
pacman.conf.propose, puis restaurer seulement si aucun changement ultérieur
ne serait écrasé. Une réinstallation des paquets n’est pas nécessaire ici.

trousseau-avant.tar conserve le trousseau avant l’import, hors sockets et verrous.
Ne pas l’extraire sur un trousseau utilisé : arrêter toute gestion de paquets,
examiner les changements de confiance intervenus depuis et préparer une
restauration séparée. La suppression aveugle de la clé ou la restauration
globale pourraient retirer une confiance utilisée par d’autres dépôts.
Cette sauvegarde ne constitue pas un instantané du système.
UNDO
printf 'Empreinte : %s\n' "$fingerprint" >> "$SNAPSHOT/RETOUR-ARRIERE.txt"
download() {
    curl --disable --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 60 \
        --output "$2" "$1" || fail "Téléchargement échoué : $1"
}
bilan_debut
download "$base/$repo.asc" "$SNAPSHOT/key.asc"
download "$server/$repo.db" "$SNAPSHOT/$repo.db"
download "$server/$repo.db.sig" "$SNAPSHOT/$repo.db.sig"
mkdir "$SNAPSHOT/verification"
key_details=$(gpg --homedir "$SNAPSHOT/verification" --batch --no-autostart --with-colons --show-keys "$SNAPSHOT/key.asc") || fail 'Clé publique illisible.'
reported=$(awk -F: '$1 == "fpr" && previous == "pub" { print $10 } { previous=$1 }' <<< "$key_details")
[[ "$reported" == "$fingerprint" ]] || fail 'Empreinte de clé inattendue.'
gpg --homedir "$SNAPSHOT/verification" --batch --no-autostart --output "$SNAPSHOT/keyring.gpg" --dearmor "$SNAPSHOT/key.asc"
gpgv --homedir "$SNAPSHOT/verification" --keyring "$SNAPSHOT/keyring.gpg" "$SNAPSHOT/$repo.db.sig" "$SNAPSHOT/$repo.db" || fail 'Signature de la base invalide.'
bilan_action 'Empreinte et signature distante vérifiées.'
gpgdir=$(pacman-conf GPGDir) || fail 'Lecture de GPGDir impossible.'
[[ "$gpgdir" == /* && "$gpgdir" != / && -d "$gpgdir" && ! -L "$gpgdir" ]] || fail 'Chemin du trousseau non pris en charge.'
parent="$gpgdir"
while [[ "$parent" != / ]]; do
    [[ ! -L "$parent" ]] || fail 'Parent symbolique dans le chemin du trousseau.'
    parent="${parent%/*}"; [[ -n "$parent" ]] || parent=/
done
tar --acls --xattrs --exclude='S.gpg-agent*' --exclude='*.lock' -C "$gpgdir" -cpf "$SNAPSHOT/trousseau-avant.tar" . || fail 'Sauvegarde du trousseau impossible ; aucun import lancé.'
printf 'Trousseau : %s\n' "$gpgdir" >> "$SNAPSHOT/RETOUR-ARRIERE.txt"
candidate=$(mktemp "${config}.candidate.XXXXXXXX") || fail 'Préparation atomique impossible.'
cp -a -- "$SNAPSHOT/pacman.conf.avant" "$candidate"
printf '[%s]\nSigLevel = Required TrustedOnly\nServer = %s\n' "$repo" "$server" > "$SNAPSHOT/repo.conf"
if grep -Fxq "$repo" <<< "$repos"; then
    actual_policy=$(pacman-conf --config "$candidate" --repo "$repo" SigLevel)
    expected_policy=$(pacman-conf --config "$SNAPSHOT/repo.conf" --repo "$repo" SigLevel)
    [[ "$actual_policy" == "$expected_policy" ]] || fail 'Politique de signature existante différente.'
else
    printf '\n' >> "$candidate"
    cat "$SNAPSHOT/repo.conf" >> "$candidate"
fi
[[ "$(pacman-conf --config "$candidate" --repo "$repo" Server)" == "$server" ]] || fail 'Configuration proposée invalide.'
cp -a -- "$candidate" "$SNAPSHOT/pacman.conf.propose"
[[ "$(cksum -- "$config")" == "$approved" ]] || fail 'Configuration changée pendant les vérifications.'
pacman-key --add "$SNAPSHOT/key.asc" || fail 'Import de clé incomplet ; sauvegarde conservée.'
pacman-key --lsign-key "$fingerprint" || fail 'Signature locale incomplète ; sauvegarde conservée.'
bilan_action "Clé importée et signée localement : $fingerprint"
if ! cmp -s -- "$candidate" "$config"; then
    [[ "$(cksum -- "$config")" == "$approved" ]] || fail 'Configuration changée après import ; fichier actuel conservé.'
    mv -T -- "$candidate" "$config"
    candidate=''
    bilan_action "Dépôt ajouté à $config."
else
    bilan_ignore 'Configuration du dépôt déjà conforme.'
fi
[[ "$(pacman-conf --config "$config" --repo "$repo" Server)" == "$server" ]] || fail 'Serveur final non confirmé.'
bilan_note 'Les paquets du dépôt nécessitent une installation séparée et autorisée.'
