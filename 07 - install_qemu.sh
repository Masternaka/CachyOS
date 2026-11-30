#!/usr/bin/env bash
# Poste CachyOS x86_64 : QEMU/KVM, libvirt local et Virt-Manager.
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
bilan_init "07 · QEMU et Virt-Manager" "$@"
export LC_ALL=C

DRY_RUN=false
NETWORK=true
SNAPSHOT=''
URI=qemu:///system
PACKAGES=(qemu-full libvirt virt-manager edk2-ovmf swtpm)

bilan_couleurs 1
step() { BILAN_ETAPE="$*"; printf '\n%b── %s/%s  %s%b\n' "$CYAN" "$1" "$STEPS" "$2" "$RESET"; }
info() { printf '  %s\n' "$*"; }
status_line() { printf '  %b[%s]%b %s\n' "$1" "$2" "$RESET" "$3"; }
ok() { status_line "$GREEN" 'OK' "$*"; }
warn() { status_line "$YELLOW" 'Attention' "$*"; }
fatal() { bilan_erreur "$*"; printf '  %b[Échec]%b %s\n' "$RED" "$ERROR_RESET" "$*" >&2; exit 1; }
confirm() {
    local answer
    printf '%s [o/N] ' "$1"
    IFS= read -r answer || return 1
    case "$answer" in o|O|oui|Oui|OUI) return 0 ;; *) return 1 ;; esac
}
show_command() { printf ' '; printf ' %q' "$@"; printf '\n'; }
virsh_system() { sudo virsh --connect "$URI" "$@"; }

# Lecture structurée : seules les définitions standard sont gérées automatiquement.
libvirt_inspect() {
    python3 - "$@" <<'CACHYOS_LIBVIRT_PYTHON'
import ipaddress
import json
import sys
import xml.etree.ElementTree as ET

def standard_xml(kind, text):
    root = ET.fromstring(text)
    if kind == 'pool':
        return (root.tag == 'pool' and root.get('type') == 'dir'
                and root.findtext('name') == 'default'
                and root.findtext('target/path') == '/var/lib/libvirt/images')
    forward, bridge, addresses = root.find('forward'), root.find('bridge'), root.findall('ip')
    return (root.tag == 'network' and root.findtext('name') == 'default'
            and forward is not None and forward.get('mode') == 'nat' and not forward.get('dev')
            and bridge is not None and bridge.get('name') == 'virbr0'
            and len(addresses) == 1 and addresses[0].get('address') == '192.168.122.1'
            and addresses[0].get('netmask', '255.255.255.0') == '255.255.255.0'
            and addresses[0].get('prefix', '24') == '24')

def network_conflict(routes, addresses, allow_bridge=False):
    target = ipaddress.ip_network('192.168.122.0/24')
    for route in json.loads(routes):
        destination = route.get('dst', 'default')
        if destination == 'default' or (allow_bridge and route.get('dev') == 'virbr0'):
            continue
        network = ipaddress.ip_network(destination, strict=False)
        if network.version == 4 and network.prefixlen and network.overlaps(target):
            return True
    for interface in json.loads(addresses):
        if allow_bridge and interface.get('ifname') == 'virbr0':
            continue
        for address in interface.get('addr_info', []):
            if address.get('family') == 'inet':
                network = ipaddress.ip_interface(f"{address['local']}/{address['prefixlen']}").network
                if network.overlaps(target):
                    return True
    return False

if __name__ == '__main__':
    try:
        value = network_conflict(sys.argv[2], sys.argv[3], len(sys.argv) > 4 and sys.argv[4] == 'yes') if sys.argv[1] == 'routes' else standard_xml(sys.argv[1], sys.argv[2])
        print('yes' if value else 'no')
    except (ET.ParseError, ValueError, KeyError, TypeError) as error:
        print(f'Lecture libvirt/réseau impossible : {error}', file=sys.stderr)
        sys.exit(1)
CACHYOS_LIBVIRT_PYTHON
}

check_nat_conflict() {
    local routes addresses conflict
    routes=$(ip -j -4 route show table all) || fatal 'Lecture des routes IPv4 impossible.'
    addresses=$(ip -j -4 address show) || fatal 'Lecture des adresses IPv4 impossible.'
    conflict=$(libvirt_inspect routes "$routes" "$addresses" "${1:-no}") || fatal 'Analyse des routes impossible.'
    [[ "$conflict" == no ]] || fatal 'Le sous-réseau 192.168.122.0/24 chevauche un réseau existant. Relancer avec --no-network ou préparer un réseau distinct.'
}

recovery_command() {
    # Ajouter chaque commande AVANT l’action ; ce fichier est une procédure à examiner.
    { printf '  '; printf '%q ' "$@"; printf '\n'; } | sudo tee -a "$SNAPSHOT/RETOUR-ARRIERE.txt" >/dev/null
}

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=true ;;
        --no-network) NETWORK=false ;;
        --help|-h)
            cat <<'HELP'
Usage : bash "07 - install_qemu.sh" [--dry-run] [--no-network]

Prépare QEMU/KVM, libvirt, Virt-Manager, le micrologiciel UEFI et le TPM virtuel.
Lancer depuis le compte utilisateur normal sur CachyOS x86_64.
Le script utilise sudo pour les actions sur les paquets et la configuration libvirt.
  --dry-run     Examiner les paquets et le plan, sans sudo ni écriture.
  --no-network  Passer la préparation du réseau NAT libvirt default.

Accords séparés pour Pacman, la configuration libvirt et une éventuelle
autorisation Polkit sans mot de passe pour la session locale.
HELP
            exit 0 ;;
        *) fatal "Option inconnue : $arg. Utiliser --help." ;;
    esac
done

if ! $NETWORK; then bilan_ignore 'Préparation du réseau NAT passée (--no-network).'; fi

STEPS=5
printf '%bCachyOS · QEMU/KVM et Virt-Manager%b\n' "$CYAN" "$RESET"
if $DRY_RUN; then
    STEPS=3
    status_line "$CYAN" 'Simulation' 'Aucun sudo nécessaire.'
else
    status_line "$CYAN" 'Privilèges' 'Lancer sans sudo. Le script utilise sudo après confirmation pour les paquets et la configuration de libvirt.'
fi
step 1 'Vérifier la machine et les prérequis'
[[ "$(uname -sm)" == 'Linux x86_64' ]] || fatal 'Linux x86_64 requis.'
[[ $EUID -ne 0 ]] || fatal 'Lancer sans sudo depuis le compte utilisateur concerné.'
cachyos_require || exit 1
for tool in pacman pacman-conf awk systemctl id grep python3; do
    command -v "$tool" >/dev/null 2>&1 || fatal "Commande requise absente : $tool."
done
systemctl show -p Version --value >/dev/null || fatal 'Le gestionnaire systemd est inaccessible.'
ACCOUNT=$(id -un)
[[ "$ACCOUNT" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*\$?$ ]] || fatal 'Nom de compte non pris en charge.'
KVM_MODULE=''
if [[ -c /dev/kvm ]]; then
    ok '/dev/kvm est disponible.'
elif grep -Eq '^flags[[:space:]]*:.*[[:space:]]vmx([[:space:]]|$)' /proc/cpuinfo; then
    KVM_MODULE=kvm_intel
elif grep -Eq '^flags[[:space:]]*:.*[[:space:]]svm([[:space:]]|$)' /proc/cpuinfo; then
    KVM_MODULE=kvm_amd
else
    warn 'Les extensions KVM ne sont pas visibles. Vérifier la virtualisation dans l’UEFI ou sur l’hyperviseur hôte.'
fi

if $NETWORK; then
    command -v ip >/dev/null || fatal 'ip est requis pour vérifier le réseau NAT.'
    PACKAGES+=(dnsmasq nftables)
fi

read_package_plan() {
    local installed listing pkg target provider_status=0 required=("${PACKAGES[@]}")
    if $NETWORK; then
        # Conserver un fournisseur iptables déjà en place.
        pacman -T iptables >/dev/null || provider_status=$?
        case "$provider_status" in
            0) ;;
            127) required+=(iptables-nft) ;;
            *) fatal 'Impossible de vérifier le fournisseur iptables.' ;;
        esac
    fi
    PLANNED_PACKAGES=("${required[@]}")
    installed=$(pacman -Qq) || fatal 'Lecture des paquets installés impossible.'
    verifier_depots_stables || fatal 'Dépôts refusés pour la transaction native.'
    REPOS="$CACHYOS_REPOS"
    PACKAGE_CONFIG="$CACHYOS_PACMAN_CONFIG"
    TARGETS=()
    for pkg in "${required[@]}"; do
        if [[ $'\n'"$installed"$'\n' == *$'\n'"$pkg"$'\n'* ]]; then continue; fi
        if [[ -z ${listing+x} ]]; then listing=$(pacman -Sl) || fatal 'Bases Pacman locales indisponibles.'; fi
        target=$(awk -v pkg="$pkg" '$2 == pkg && !found {print $1 "/" $2; found=1}' <<< "$listing")
        case "${target%%/*}" in
            core|extra|multilib|cachyos|cachyos-v3|cachyos-v4|cachyos-znver4|\
            cachyos-core-v3|cachyos-extra-v3|cachyos-core-v4|cachyos-extra-v4|\
            cachyos-core-znver4|cachyos-extra-znver4) TARGETS+=("$target") ;;
            *) fatal "Paquet $pkg introuvable dans les dépôts officiels configurés ou masqué par un dépôt tiers." ;;
        esac
    done
}

unit_configured() {
    local state
    state=$(systemctl show "$1" -p ActiveState -p UnitFileState) || fatal "État de l’unité inaccessible : $1."
    [[ $'\n'"$state"$'\n' == *$'\nActiveState=active\n'* ||
       $'\n'"$state"$'\n' == *$'\nUnitFileState=enabled\n'* ||
       $'\n'"$state"$'\n' == *$'\nUnitFileState=enabled-runtime\n'* ]]
}

select_units() {
    UNITS=(libvirtd.service)
    local unit
    for unit in virtqemud.socket virtqemud.service virtnetworkd.socket virtnetworkd.service virtstoraged.socket virtstoraged.service; do
        if unit_configured "$unit"; then
            UNITS=(virtqemud.socket virtnetworkd.socket virtstoraged.socket)
            if unit_configured libvirtd.socket || unit_configured libvirtd.service; then
                fatal 'Libvirt monolithique et modulaire sont déjà activés. Examiner les unités avant application.'
            fi
            break
        fi
    done
}

step 2 'Examiner les paquets, le réseau et l’accès local'
read_package_plan
select_units
info "Paquets : ${PLANNED_PACKAGES[*]}"
info "Unités locales prévues : ${UNITS[*]}"
info "Compte graphique : $ACCOUNT · Connexion : $URI"
if $NETWORK; then
    warn 'Le réseau NAT default peut créer virbr0 (192.168.122.0/24), un service DHCP/DNS et des règles de filtrage libvirt.'
fi
if [[ -n "$KVM_MODULE" ]]; then info "Chargement prévu du module $KVM_MODULE si /dev/kvm est toujours absent."; fi
info 'Stockage : préparer le pool default dans /var/lib/libvirt/images si absent.'
if (( ${#TARGETS[@]} > 0 )); then
    warn 'L’installation des paquets manquants entraîne une mise à jour système complète.'
    info "Dépôts actifs : ${REPOS//$'\n'/, }"
    show_command sudo pacman -Syu --needed -- "${TARGETS[@]}"
fi
if $DRY_RUN; then
    step 3 'Limites de l’aperçu'
    info 'L’état des réseaux et pools sera lu après accord pour la configuration libvirt.'
    exit 0
fi

step 3 'Confirmer et installer les paquets manquants'
[[ -t 0 && -t 1 ]] || fatal 'Utiliser un terminal interactif pour appliquer.'
command -v sudo >/dev/null || fatal 'sudo est requis pour l’application.'
create_snapshot() {
    SNAPSHOT=$(sudo mktemp -d /var/tmp/cachyos-qemu.XXXXXXXX) || fatal 'Sauvegarde privée impossible.'
    status_line "$VIOLET" 'Sauvegarde privée' "$SNAPSHOT"
    sudo tee "$SNAPSHOT/RETOUR-ARRIERE.txt" >/dev/null <<'UNDO'
Retour arrière à examiner depuis un accès local, sans VM en cours d’exécution.
Les commandes ci-dessous annulent des activations ou définitions ajoutées.
Ne les exécuter que si ces ressources correspondent toujours à cette opération.
Les fichiers XML et états avant modification sont dans ce dossier privé.
Une mise à jour Pacman n’est pas annulée. Ne jamais supprimer les disques des VM.
Les commandes net-destroy/pool-destroy arrêtent des ressources : vérifier les VM
et utilisateurs avant toute exécution. Les lignes sont enregistrées avant l’action ;
une action ayant échoué peut donc ne pas nécessiter d’annulation.
UNDO
}
if (( ${#TARGETS[@]} > 0 )); then
    confirm 'Autoriser les paquets annoncés et la mise à jour système ?' || { bilan_annule 'Installation des paquets refusée.'; info 'Installation annulée.'; exit 0; }
    bilan_verrou || exit 1
    approved=$(printf '%s\n' "$REPOS" "$PACKAGE_CONFIG" "${TARGETS[@]}")
    read_package_plan
    [[ "$approved" == "$(printf '%s\n' "$REPOS" "$PACKAGE_CONFIG" "${TARGETS[@]}")" ]] || fatal 'Le plan Pacman a changé. Relancer.'
    create_snapshot
    pacman -Q | sudo tee "$SNAPSHOT/paquets-avant.txt" >/dev/null
    printf '%s\n' "$PACKAGE_CONFIG" | sudo tee "$SNAPSHOT/pacman-conf-avant.txt" >/dev/null
    bilan_debut
    sudo pacman -Syu --needed -- "${TARGETS[@]}" || fatal 'Transaction Pacman échouée. Consulter /var/log/pacman.log.'
    pacman -Q | sudo tee "$SNAPSHOT/paquets-apres.txt" >/dev/null
    bilan_action 'Transaction Pacman terminée ; inventaire final enregistré.'
    read_package_plan
    (( ${#TARGETS[@]} == 0 )) || fatal 'Des paquets requis sont encore manquants.'
    status_line "$GREEN" 'Installation vérifiée' 'Tous les paquets requis sont présents.'
else
    status_line "$BLUE" 'Déjà installés' 'Tous les paquets requis sont présents.'
fi
command -v virsh >/dev/null || fatal 'Commande virsh absente après vérification du paquet libvirt. Voir docs/qemu.md.'
command -v virt-manager >/dev/null || fatal 'Commande virt-manager absente après vérification du paquet virt-manager. Voir docs/qemu.md.'

step 4 'Confirmer et préparer libvirt'
select_units
info "Activer au démarrage et démarrer si nécessaire : ${UNITS[*]}"
info 'Le stockage et le réseau existants seront lus avant toute modification les concernant.'
warn 'Le démarrage de libvirt peut lancer les ressources et VM déjà configurées pour le démarrage automatique.'
if ! confirm 'Autoriser la sauvegarde et la configuration libvirt annoncées ?'; then
    bilan_annule 'Configuration libvirt refusée ; conserver les éventuels paquets déjà installés.'
    info 'Configuration annulée. Les paquets installés restent présents.'
    if [[ -n "$SNAPSHOT" ]]; then info "Inventaire : $SNAPSHOT"; fi
    exit 0
fi
bilan_verrou || exit 1
approved_units="${UNITS[*]}"
select_units
[[ "${UNITS[*]}" == "$approved_units" ]] || fatal 'Les unités sélectionnées ont changé. Relancer.'
if [[ -z "$SNAPSHOT" ]]; then create_snapshot; fi
sudo cp -a -- /etc/libvirt "$SNAPSHOT/libvirt"
systemctl show "${UNITS[@]}" -p Id -p ActiveState -p UnitFileState |
    sudo tee "$SNAPSHOT/unites-avant.txt" >/dev/null
if [[ -n "$KVM_MODULE" && ! -c /dev/kvm ]]; then
    bilan_debut
    sudo modprobe "$KVM_MODULE" || { bilan_avertissement 'Chargement KVM impossible.'; warn 'Chargement KVM impossible. Vérifier l’UEFI et le noyau en cours.'; }
fi
for unit in "${UNITS[@]}"; do
    before_active=$(systemctl is-active "$unit") || before_active='inactive'
    before_boot=$(systemctl is-enabled "$unit") || before_boot='disabled'
    case "$before_boot" in
        enabled) ;;
        enabled-runtime)
            recovery_command systemctl disable "$unit"
            recovery_command systemctl enable --runtime "$unit" ;;
        disabled) recovery_command systemctl disable "$unit" ;;
        *) fatal "État d’activation à examiner : $unit ($before_boot)" ;;
    esac
    if [[ "$before_active" != active ]]; then recovery_command systemctl stop "$unit"; fi
 done
bilan_debut
sudo systemctl enable --now "${UNITS[@]}"
for unit in "${UNITS[@]}"; do
    systemctl is-active "$unit" >/dev/null && systemctl is-enabled "$unit" >/dev/null || fatal "Activation de $unit non confirmée."
    bilan_action "$unit : actif et activé, état vérifié avant les changements de stockage/réseau."
done
virsh_system list --all | sudo tee "$SNAPSHOT/mes-vm.txt" >/dev/null

pool_names=$(virsh_system pool-list --all --name) || fatal 'Lecture des pools impossible.'
if ! grep -Fxq default <<< "$pool_names"; then
    [[ -d /var/lib/libvirt/images && ! -L /var/lib/libvirt/images ]] || fatal 'Répertoire de stockage par défaut indisponible.'
    recovery_command virsh --connect "$URI" pool-undefine default
    virsh_system pool-define-as default dir --target /var/lib/libvirt/images
    info 'Pool default défini.'
fi
pool_xml=$(virsh_system pool-dumpxml default) || fatal 'Lecture de la définition du pool impossible.'
pool_info=$(virsh_system pool-info default) || fatal 'Lecture de l’état du pool impossible.'
printf '%s\n' "$pool_info" | sudo tee "$SNAPSHOT/pool-default-avant.txt" >/dev/null
POOL_MANAGED=false
pool_standard=$(libvirt_inspect pool "$pool_xml") || fatal 'XML du pool illisible.'
printf '%s\n' "$pool_xml" | sudo tee "$SNAPSHOT/pool-default-avant.xml" >/dev/null
if [[ "$pool_standard" == yes ]] && grep -Eq '^Persistent:[[:space:]]+yes$' <<< "$pool_info"; then
    if grep -Eq '^State:[[:space:]]+inactive$' <<< "$pool_info"; then
        recovery_command virsh --connect "$URI" pool-destroy default
        virsh_system pool-start default
    fi
    if ! grep -Eq '^Autostart:[[:space:]]+yes$' <<< "$pool_info"; then
        recovery_command virsh --connect "$URI" pool-autostart default --disable
        virsh_system pool-autostart default
    fi
    POOL_MANAGED=true
else
    bilan_ignore 'Pool default personnalisé ou transitoire conservé.'
    info 'Pool default personnalisé ou transitoire : configuration conservée.'
fi

NET_MANAGED=false
if $NETWORK; then
    net_names=$(virsh_system net-list --all --name) || fatal 'Lecture des réseaux impossible.'
    if ! grep -Fxq default <<< "$net_names"; then
        check_nat_conflict
        recovery_command virsh --connect "$URI" net-undefine default
        sudo tee "$SNAPSHOT/nat-default.xml" >/dev/null <<'XML'
<network>
  <name>default</name>
  <forward mode='nat'/>
  <bridge name='virbr0' stp='on' delay='0'/>
  <ip address='192.168.122.1' netmask='255.255.255.0'>
    <dhcp><range start='192.168.122.2' end='192.168.122.254'/></dhcp>
  </ip>
</network>
XML
        virsh_system net-define "$SNAPSHOT/nat-default.xml"
        info 'Réseau NAT default défini.'
    fi
    net_xml=$(virsh_system net-dumpxml default) || fatal 'Lecture de la définition réseau impossible.'
    net_info=$(virsh_system net-info default) || fatal 'Lecture de l’état réseau impossible.'
    net_standard=$(libvirt_inspect network "$net_xml") || fatal 'XML du réseau illisible.'
    printf '%s\n' "$net_xml" | sudo tee "$SNAPSHOT/reseau-default-avant.xml" >/dev/null
    if [[ "$net_standard" == yes ]] && grep -Eq '^Persistent:[[:space:]]+yes$' <<< "$net_info"; then
        printf '%s\n' "$net_info" | sudo tee "$SNAPSHOT/reseau-default-avant.txt" >/dev/null
        if ! grep -Eq '^Active:[[:space:]]+yes$' <<< "$net_info"; then
            check_nat_conflict yes
            recovery_command virsh --connect "$URI" net-destroy default
            virsh_system net-start default
        fi
        if ! grep -Eq '^Autostart:[[:space:]]+yes$' <<< "$net_info"; then
            recovery_command virsh --connect "$URI" net-autostart default --disable
            virsh_system net-autostart default
        fi
        NET_MANAGED=true
    else
        bilan_ignore 'Réseau default personnalisé ou transitoire conservé.'
        warn 'Réseau default personnalisé ou transitoire : configuration conservée.'
    fi
fi

RULE=/etc/polkit-1/rules.d/49-cachyos-libvirt.rules
warn "L’accès Polkit facultatif donne à $ACCOUNT le contrôle complet de libvirt depuis une session locale active."
if confirm "Autoriser cet accès sans mot de passe via $RULE ?"; then
    rule_payload=$(printf '%s\n' 'polkit.addRule(function (action, subject) {' \
        '    if (action.id === "org.libvirt.unix.manage" && subject.local && subject.active &&' \
        "        subject.user === \"$ACCOUNT\") {" \
        '        return polkit.Result.YES;' '    }' '});')
    printf '%s\n' "$rule_payload" | sudo tee "$SNAPSHOT/polkit-propose.rules" >/dev/null
    if sudo test -e "$RULE" || sudo test -L "$RULE"; then
        sudo test -f "$RULE" && ! sudo test -L "$RULE" &&
            sudo cmp -s "$SNAPSHOT/polkit-propose.rules" "$RULE" || fatal "Fichier Polkit différent : $RULE."
    else
        bilan_debut
        printf '  Comparer %s à polkit-propose.rules avant retrait manuel éventuel.\n' "$RULE" | sudo tee -a "$SNAPSHOT/RETOUR-ARRIERE.txt" >/dev/null
        sudo install -m 0644 -- "$SNAPSHOT/polkit-propose.rules" "$RULE"
    fi
    bilan_action "Accès local Polkit conforme : $RULE."
    ok "Accès local enregistré dans $RULE."
else
    bilan_ignore 'Accès Polkit facultatif refusé ; politique existante conservée.'
    info 'Les règles Polkit de la machine déterminent l’authentification dans Virt-Manager.'
fi

step 5 'Vérifier les services, le stockage et le réseau'
for unit in "${UNITS[@]}"; do
    active_rc=0 boot_rc=0
    active_state=$(systemctl is-active "$unit") || active_rc=$?
    boot_state=$(systemctl is-enabled "$unit") || boot_rc=$?
    active_color="$YELLOW" boot_color="$YELLOW"
    if [[ "$active_state" == active ]]; then active_color="$GREEN"; fi
    if [[ "$active_state" == failed ]]; then active_color="$STATE_RED"; fi
    if [[ "$boot_state" == enabled ]]; then boot_color="$BLUE"; fi
    printf '  %s  Démarrage %b[%s]%b  ·  État %b[%s]%b\n' \
        "$unit" "$boot_color" "${boot_state:-inconnu}" "$RESET" "$active_color" "${active_state:-inconnu}" "$RESET"
    (( active_rc == 0 )) || fatal "Unité non active : $unit."
    (( boot_rc == 0 )) || fatal "Unité non activée au démarrage : $unit."
done
pool_info=$(virsh_system pool-info default)
printf '%s\n' "$pool_info"
if $POOL_MANAGED; then
    grep -Eq '^State:[[:space:]]+running$' <<< "$pool_info" &&
        grep -Eq '^Autostart:[[:space:]]+yes$' <<< "$pool_info" ||
        fatal 'Le pool standard n’est pas actif ou son démarrage automatique n’est pas confirmé.'
    bilan_action 'Pool default actif et démarrage automatique vérifié.'
    status_line "$GREEN" 'Stockage actif' 'Pool default · démarrage automatique confirmé.'
fi
if $NETWORK; then
    net_info=$(virsh_system net-info default)
    printf '%s\n' "$net_info"
    if $NET_MANAGED; then
        grep -Eq '^Active:[[:space:]]+yes$' <<< "$net_info" &&
            grep -Eq '^Autostart:[[:space:]]+yes$' <<< "$net_info" ||
            fatal 'Le réseau NAT n’est pas actif ou son démarrage automatique n’est pas confirmé.'
        bilan_action 'Réseau NAT default actif et démarrage automatique vérifié.'
        status_line "$GREEN" 'NAT actif' 'Réseau default · démarrage automatique confirmé.'
    fi
fi
if [[ -c /dev/kvm ]] && virsh_system domcapabilities --virttype kvm >/dev/null; then
    ok 'Capacités KVM confirmées par libvirt.'
else
    bilan_avertissement 'Capacités KVM non confirmées ; vérifier avant de démarrer une VM.'
    warn 'Capacités KVM non confirmées. Une VM de test reste à démarrer après diagnostic.'
fi
bilan_note 'Démarrer une VM de test pour vérifier le disque, KVM et la connectivité de l’invité.'
show_command virt-manager --connect "$URI"
