#!/usr/bin/env bash

set -Eeuo pipefail

# Réglages et modules personnels ; le moteur intégré est plus bas.
DRY_RUN=false
INTERACTIVE=false
USE_THEME=true
STARSHIP_PALETTE=mocha
REPLACE_COMMANDS=false
MODE=
ONLY=''
RESTORE=''
FZF_TAB_URL='https://github.com/Aloxaf/fzf-tab.git'
FZF_TAB_VERSION='v1.3.0'
FZF_TAB_COMMIT='d7e0234614dbe5369fdd760907d12c0e05a4dccc'
FZF_TAB_PACKAGE=''
FZF_TAB_SOURCE=''
SHELLS_FILE='/etc/shells'
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ALL_MODULES=(zsh starship yazi btop tealdeer bat fzf zoxide eza ripgrep fd delta lazygit kitty foot duf)
REPORT=()
SESSION=''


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
bilan_init "04 · Zsh et terminal" "$@"

# =============================================================================
# Sélection et aide : aucune modification avant les confirmations dédiées
# =============================================================================

bilan_couleurs 2

status_line() { printf '  %b[%s]%b %s\n' "$1" "$2" "$RESET" "$3" >&2; }
info() { status_line "$BOLD" 'Info' "$*"; }
ok() { status_line "$GREEN" 'OK' "$*"; }
warn() { status_line "$YELLOW" 'Attention' "$*"; }
dry() { status_line "$CYAN" 'Simulation' "$*"; }
error() { bilan_erreur "$*"; status_line "$RED" 'Échec' "$*"; }
fatal() { error "$1"; exit "${2:-1}"; }
step() { BILAN_ETAPE="$*";
    printf '\n%b── %s/6  %s%b\n' "$CYAN" "$1" "$2" "$RESET" >&2
}
confirm() {
    local reply=''
    printf '%s [o/N] ' "$1" >&2
    IFS= read -r reply || return 1
    [[ "$reply" == o || "$reply" == O || "$reply" == oui || "$reply" == OUI ]]
}
read_choice() {
    printf '%b%s%b ' "$BOLD" "$1" "$RESET" >&2
    IFS= read -r CHOICE || fatal 'Saisie interrompue avant application.'
    if [[ "$CHOICE" == q || "$CHOICE" == Q ]]; then
        bilan_annule 'Annulé depuis le menu, avant application.'
        exit 0
    fi
}
show_help() {
    cat <<'HELP'
Usage : bash "04 - install_zsh.sh" [options]

Installe les outils choisis puis prépare leur intégration depuis Dotfiles.
Utilisateur normal uniquement. Kitty et Foot utilisent JetBrainsMono Nerd Font.
Le script utilise sudo seulement si Pacman doit installer des paquets natifs.
Le module Yazi prépare aussi Micro comme éditeur de texte par défaut.
Depuis Fish, lancer avec bash comme dans les exemples. Fish peut rester
le shell de connexion.

  --dry-run           Plan sans écriture, téléchargement ou installation
  --mode copy|stow     Copies (défaut) ou liens GNU Stow
  --only LISTE         Modules séparés par virgules ; défaut : les 16 modules
  --restore DOSSIER    Restaurer une session sauvegardée (confirmation requise)
  --help, -h           Afficher l'aide

Dans un terminal, sans --mode ni --only, le menu propose les modules,
le mode de déploiement, le thème Starship et les alias Zsh.

Modules : zsh,starship,yazi,btop,tealdeer,bat,fzf,zoxide,eza,ripgrep,fd,delta,
          lazygit,kitty,foot,duf
duf affiche l'espace disque sans configuration à déployer ni alias pour df.
Exemples :
  bash "04 - install_zsh.sh" --dry-run
  bash "04 - install_zsh.sh" --mode stow --only zsh,starship,kitty,foot

Accords distincts : paquets/mise à jour système, téléchargement éventuel fzf-tab,
déploiement sauvegardé, cache tldr et changement du shell.
GNU Stow est prévu dans les deux modes pour pouvoir être utilisé ultérieurement.
Aucun paquet manquant n'est installé sans confirmation ni --noconfirm.
HELP
}
# Moteur intégré : Python reçoit le code en argument pour garder stdin libre
# pour les confirmations, y compris pendant la restauration.
deploy_engine() {
    local engine_source=''
    IFS= read -r -d '' engine_source <<'CACHYOS_ZSH_PYTHON' || [[ -n "$engine_source" ]]
#!/usr/bin/env python3
"""Déployer les configurations explicitement sélectionnées, sans installation.

preview n'écrit rien. deploy exige le jeton du plan approuvé. Les sources restent
intactes. Le journal et une copie de ce moteur permettent une restauration future.
"""
import argparse
import fcntl
import hashlib
import importlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import tempfile

# Le lanceur fournit la source ; une copie de restauration se lit elle-même.
ENGINE_SOURCE = globals().get("ENGINE_SOURCE") or Path(__file__).read_text()

MODULES = ('zsh', 'starship', 'yazi', 'btop', 'tealdeer', 'bat', 'fzf', 'zoxide',
           'eza', 'ripgrep', 'fd', 'delta', 'lazygit', 'kitty', 'foot', 'duf')
# Ces outils sont installés sans fichier de configuration ni paquet Stow.
PACKAGE_ONLY = ('duf',)
STARSHIP_PALETTES = ('mocha', 'macchiato', 'frappe', 'latte')
FONT = 'JetBrainsMono Nerd Font'
START = '# >>> cachyos-zsh-font'
END = '# <<< cachyos-zsh-font'


class Refused(RuntimeError):
    pass


def info(message):
    print(message, file=sys.stderr)


def preview_file(entry):
    state = entry['before']['kind']
    if matches(Path(entry['target']), wanted(entry)):
        label, color = 'Conforme', '1;32'
    elif entry['method'] == 'stow':
        label, color = 'À lier', '1;36'
    elif state == 'missing':
        label, color = 'À créer', '1;36'
    else:
        label, color = 'À remplacer', '1;33'
    label = f'[{label}]'
    if (sys.stderr.isatty() and not os.environ.get('NO_COLOR')
            and os.environ.get('TERM', 'dumb') != 'dumb'):
        label = f'\033[{color}m{label}\033[0m'
    states = {'missing': 'absent', 'file': 'fichier', 'link': 'lien'}
    info(f'  {label} {entry["target"]} (avant : {states[state]})')


def digest(data):
    return hashlib.sha256(data).hexdigest()


def signature(path):
    if path.is_symlink():
        return {'kind': 'link', 'link': os.readlink(path)}
    if not path.exists():
        return {'kind': 'missing'}
    if not path.is_file():
        raise Refused('Cible non régulière : ' + str(path))
    return {'kind': 'file', 'sha256': digest(path.read_bytes()),
            'mode': stat.S_IMODE(path.stat().st_mode)}


def check_parents(target, home):
    if target == home or home not in target.parents:
        raise Refused('Cible en dehors du dossier personnel : ' + str(target))
    parent = target.parent
    while parent != home:
        if parent.is_symlink() or (parent.exists() and not parent.is_dir()):
            raise Refused('Parent redirigé ou non répertoire : ' + str(parent))
        parent = parent.parent


def terminal_font(data, terminal):
    """Modifier seulement les polices en copie ; préserver les autres réglages."""
    text = data.decode('utf-8')
    size = 'size=11'
    if terminal == 'foot':
        # Lire aussi la taille du bloc géré précédent avant de le retirer.
        section = 'main'
        for original in text.splitlines():
            header = re.match(r'\s*\[([^]]+)\]\s*$', original)
            if header:
                section = header.group(1)
            if section == 'main' and re.match(r'^\s*font\s*=', original):
                previous_size = re.search(r':((?:pixel)?size=[0-9]+(?:\.[0-9]+)?)', original)
                if previous_size:
                    size = previous_size.group(1)
    text = re.sub(r'(?ms)^' + re.escape(START) + r'\n.*?^' + re.escape(END) + r'\n?', '', text)
    lines, section = [], 'main'
    keys = ('font_family', 'bold_font', 'italic_font', 'bold_italic_font') if terminal == 'kitty' else (
        'font', 'font-bold', 'font-italic', 'font-bold-italic')
    for line in text.splitlines():
        match = re.match(r'\s*\[([^]]+)\]\s*$', line)
        if match:
            section = match.group(1)
        active = re.match(r'^\s*(' + '|'.join(map(re.escape, keys)) + r')(?:\s*=\s*|\s+)(.*)$', line)
        if active and (terminal == 'kitty' or section == 'main'):
            if active.group(1) == 'font':
                found = re.search(r':((?:pixel)?size=[0-9]+(?:\.[0-9]+)?)', active.group(2))
                if found:
                    size = found.group(1)
            line = '# Ancien réglage de police : ' + line
        lines.append(line)
    if terminal == 'kitty':
        block = f'font_family {FONT}\nbold_font auto\nitalic_font auto\nbold_italic_font auto'
    else:
        block = (f'[main]\nfont={FONT}:{size}\nfont-bold={FONT}:style=Bold:{size}\n'
                 f'font-italic={FONT}:style=Italic:{size}\nfont-bold-italic={FONT}:style=Bold Italic:{size}')
    return ('\n'.join(lines).rstrip() + '\n\n' + START + '\n' + block + '\n' + END + '\n').encode()


def settings(args):
    return (f'# Réglages de cette installation ; surcharges : ~/.zshrc.local.pre\n'
            f'typeset -g CACHYOS_ZSH_REPLACE_COMMANDS=${{CACHYOS_ZSH_REPLACE_COMMANDS:-{args.replace_commands}}}\n'
            f'typeset -g CACHYOS_ZSH_USE_THEME=${{CACHYOS_ZSH_USE_THEME:-{args.use_theme}}}\n'
            'if [[ -z ${CACHYOS_ZSH_FZF_TAB_SOURCE:-} ]]; then\n'
            f'    typeset -g CACHYOS_ZSH_FZF_TAB_SOURCE={shlex.quote(args.fzf_source)}\nfi\n').encode()


def prepare(args):
    repo = Path(args.repo).resolve()
    home = Path(os.path.abspath(args.home))
    if not home.is_dir() or home.is_symlink():
        raise Refused('Dossier personnel absent ou symbolique.')
    config = Path(os.path.abspath(os.environ.get('XDG_CONFIG_HOME', str(home / '.config'))))
    zdotdir = Path(os.path.abspath(os.environ.get('ZDOTDIR', str(home))))
    if args.mode == 'stow':
        if config != home / '.config' or zdotdir != home:
            raise Refused('Stow exige ici ~/.config et ~/.zshrc ; utiliser le mode copy pour les chemins XDG personnalisés.')
        for rc in (home / '.stowrc', repo / '.stowrc', home / '.stow-global-ignore', Path('/etc/stowrc')):
            if rc.exists() or rc.is_symlink():
                raise Refused('Règle Stow implicite à examiner avant application : ' + str(rc))
    modules = args.packages.split(',')
    if not modules or len(set(modules)) != len(modules) or any(module not in MODULES for module in modules):
        raise Refused('Liste de paquets vide, inconnue ou dupliquée.')
    palette = getattr(args, 'palette', 'mocha')
    if palette not in STARSHIP_PALETTES:
        raise Refused('Variante Catppuccin inconnue : ' + palette)
    files, seen = [], set()
    for module in modules:
        if module in PACKAGE_ONLY:
            continue
        base = repo / 'Dotfiles' / module
        # Variante propre au compte : un lien Stow partagerait la palette du dépôt.
        method = 'copy' if module == 'starship' and palette != 'mocha' else args.mode
        if not base.is_dir() or base.is_symlink():
            raise Refused('Paquet source absent ou symbolique : ' + str(base))
        for source in sorted(base.rglob('*')):
            if source.is_symlink():
                raise Refused('Source symbolique refusée : ' + str(source))
            if source.is_dir():
                continue
            if not source.is_file() or source.name == '.stow-local-ignore':
                raise Refused('Source spéciale ou règle implicite : ' + str(source))
            relative = source.relative_to(base)
            if relative == Path('.zshrc'):
                target = zdotdir / '.zshrc'
            elif relative.parts[0] == '.config':
                target = config.joinpath(*relative.parts[1:])
            else:
                raise Refused('Chemin source non pris en charge : ' + str(relative))
            check_parents(target, home)
            if target in seen:
                raise Refused('Cible dupliquée : ' + str(target))
            seen.add(target)
            before = signature(target)
            if before['kind'] == 'link' and target.resolve() != source.resolve():
                raise Refused('Lien externe conservé, migration manuelle requise : ' + str(target))
            source_content = content = source.read_bytes()
            if module == 'starship' and relative == Path('.config/starship.toml') and palette != 'mocha':
                palette_name = f'catppuccin_{palette}'
                template = content.decode('utf-8')
                if f'[palettes.{palette_name}]' not in template:
                    raise Refused('Variante absente du thème Starship : ' + palette_name)
                rendered, count = re.subn(r'^palette = "catppuccin_mocha"$',
                                          f'palette = "{palette_name}"', template, flags=re.M)
                if count != 1:
                    raise Refused('Sélecteur de palette Starship introuvable ou dupliqué.')
                content = rendered.encode('utf-8')
            if args.mode == 'copy' and module in ('kitty', 'foot') and before['kind'] != 'missing':
                content = terminal_font(target.read_bytes(), module)
            files.append({'target': str(target), 'source': str(source), 'module': module,
                          'content': content.hex(), 'source_hash': digest(source_content),
                          'before': before, 'method': method})
    if 'zsh' in modules:
        target = config / 'cachyos-zsh/install-settings.zsh'
        check_parents(target, home)
        if target in seen or target.is_symlink():
            raise Refused('Fichier de réglages redirigé ou en conflit : ' + str(target))
        files.append({'target': str(target), 'source': None, 'module': 'zsh',
                      'content': settings(args).hex(), 'source_hash': None,
                      'before': signature(target), 'method': 'copy'})
    if 'delta' in modules:
        target = home / '.gitconfig'
        # ~/.gitconfig est prioritaire sur ~/.config/git/config. Ne modifier que
        # la présentation, en conservant intégralement les sections personnelles.
        if target.exists() or target.is_symlink():
            if target.is_symlink():
                raise Refused('.gitconfig symbolique : intervention manuelle requise, aucun écrasement.')
            original = target.read_text()
            marker = '# >>> cachyos-zsh-delta'
            original = re.sub(r'(?ms)^' + re.escape(marker) + r'\n.*?^# <<< cachyos-zsh-delta\n?', '', original)
            content = (original.rstrip() + '\n\n' + marker + '\n[core]\n    pager = delta\n'
                       '[interactive]\n    diffFilter = delta --color-only\n# <<< cachyos-zsh-delta\n').encode()
            files.append({'target': str(target), 'source': None, 'module': 'delta',
                          'content': content.hex(), 'source_hash': None,
                          'before': signature(target), 'method': 'copy'})
    plan = {'home': str(home), 'repo': str(repo), 'mode': args.mode, 'modules': modules, 'files': files}
    token = digest(json.dumps(plan, sort_keys=True).encode())
    return plan, token


def wanted(entry):
    if entry['method'] == 'stow':
        return {'kind': 'link', 'resolved': str(Path(entry['source']).resolve())}
    return {'kind': 'file', 'sha256': digest(bytes.fromhex(entry['content']))}


def matches(path, desired):
    if desired['kind'] == 'link' and 'resolved' in desired:
        return path.is_symlink() and str(path.resolve()) == desired['resolved']
    actual = signature(path)
    return all(actual.get(key) == value for key, value in desired.items())


def atomic_bytes(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=path.name + '.stage.', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
            os.fchmod(stream.fileno(), mode)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def write_journal(session, journal):
    atomic_bytes(session / 'journal.json', (json.dumps(journal, ensure_ascii=False, indent=2) + '\n').encode())


def validate_zsh(plan):
    for entry in plan['files']:
        if Path(entry['target']).name == '.zshrc' or entry['target'].endswith('.zsh'):
            result = subprocess.run(['zsh', '-f', '-n'], input=bytes.fromhex(entry['content']), capture_output=True)
            if result.returncode:
                raise Refused('Syntaxe Zsh invalide : ' + entry['target'] + '\n' + result.stderr.decode(errors='replace'))
    documents = [entry for entry in plan['files'] if entry['target'].endswith('.toml')]
    if documents:
        try:
            parser = importlib.import_module('tomllib')
        except ImportError:
            try:
                parser = importlib.import_module('pip._vendor.tomli')
            except ImportError:
                raise Refused('Un parseur TOML existant est requis (tomllib avec Python 3.11+, ou tomli fourni par pip). Aucun outil installé automatiquement.')
        for entry in documents:
            try:
                parser.loads(bytes.fromhex(entry['content']).decode('utf-8'))
            except ValueError as error:
                raise Refused('Syntaxe TOML invalide : ' + entry['target'] + ' : ' + str(error))


def restore_files(session, journal, finish=True):
    # Tout vérifier avant de restaurer : ne jamais écraser une édition ultérieure.
    active = [entry for entry in journal['files'] if entry.get('started')]
    for entry in active:
        target = Path(entry['target'])
        check_parents(target, Path(journal['home']))
        if not (matches(target, entry['before']) or matches(target, wanted(entry)) or
                (entry['method'] == 'stow' and signature(target)['kind'] == 'missing')):
            raise Refused('Fichier modifié depuis le déploiement, restauration refusée : ' + str(target))
    for entry in reversed(active):
        target, before = Path(entry['target']), entry['before']
        if matches(target, before):
            continue
        if before['kind'] == 'file':
            atomic_bytes(target, (session / entry['backup']).read_bytes(), before['mode'])
        elif before['kind'] == 'link':
            if target.exists() or target.is_symlink():
                target.unlink()
            target.symlink_to(before['link'])
        elif target.exists() or target.is_symlink():
            target.unlink()
    journal['status'] = 'restored' if finish else 'files-restored'
    write_journal(session, journal)


def deploy(args):
    plan, token = prepare(args)
    stow_modules = list(dict.fromkeys(entry['module'] for entry in plan['files'] if entry['method'] == 'stow'))
    if args.command == 'status':
        print('conforme' if all(matches(Path(entry['target']), wanted(entry)) for entry in plan['files']) else 'modifier')
        return
    if args.command == 'preview':
        changed = [entry for entry in plan['files'] if not matches(Path(entry['target']), wanted(entry))]
        info(f"Configurations : {len(changed)} à adapter, {len(plan['files']) - len(changed)} déjà conformes.")
        for entry in changed:
            preview_file(entry)
        if any(module in plan['modules'] for module in ('kitty', 'foot')):
            info('Police : JetBrainsMono Nerd Font pour les terminaux choisis. En copie, les autres réglages sont conservés ; en Stow, les configurations canoniques sont liées après sauvegarde.')
        if any(entry['module'] == 'delta' and entry['source'] is None for entry in plan['files']):
            info('Delta : compléter le .gitconfig existant uniquement pour le pager et diffFilter ; identité et autres réglages conservés, fichier intégralement sauvegardé.')
        print(token)
        return
    if token != args.expected:
        raise Refused('Sources ou cibles modifiées depuis le plan approuvé ; relancer la préparation.')
    validate_zsh(plan)
    if stow_modules and not shutil.which('stow'):
        raise Refused('GNU Stow absent ; aucune configuration modifiée.')
    home = Path(plan['home'])
    state_root = Path(os.path.abspath(args.state_root))
    check_parents(state_root / 'placeholder', home)
    state_root.mkdir(parents=True, exist_ok=True)
    lock_path = state_root / '.deployment.lock'
    if lock_path.is_symlink():
        raise Refused('Verrou symbolique refusé.')
    with lock_path.open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refused('Une autre configuration est en cours.')
        # Revalider après acquisition du verrou, sans réutiliser un état ancien.
        fresh, fresh_token = prepare(args)
        if fresh_token != token:
            raise Refused('Configuration modifiée pendant la préparation.')
        session = Path(tempfile.mkdtemp(prefix='deployment.', dir=state_root))
        session.chmod(0o700)
        journal = dict(fresh, uid=os.getuid(), status='preparing')
        for index, entry in enumerate(journal['files']):
            entry['backup'] = f'original.{index}'
            entry['started'] = False
            if entry['before']['kind'] == 'file':
                shutil.copy2(entry['target'], session / entry['backup'])
        atomic_bytes(session / 'restore_engine.py', ENGINE_SOURCE.encode())
        undo = '#!/usr/bin/env bash\nset -euo pipefail\nexec python3 -B ' + shlex.quote(str(session / 'restore_engine.py')) + ' restore ' + shlex.quote(str(session)) + '\n'
        atomic_bytes(session / 'restaurer.sh', undo.encode())
        write_journal(session, journal)
        info('Sauvegardes et retour arrière : ' + str(session))
        try:
            for entry in journal['files']:
                target = Path(entry['target'])
                check_parents(target, home)
                if not matches(target, entry['before']):
                    raise Refused('Cible modifiée avant remplacement : ' + str(target))
                if matches(target, wanted(entry)):
                    continue
                entry['started'] = True
                write_journal(session, journal)
                if entry['method'] == 'copy':
                    atomic_bytes(target, bytes.fromhex(entry['content']), entry['before'].get('mode', 0o600))
                elif target.exists() or target.is_symlink():
                    target.unlink()
            if stow_modules:
                command = ['stow', '--dir=' + str(Path(args.repo).resolve() / 'Dotfiles'),
                           '--target=' + str(home), '--no-folding', '--verbose']
                for operation in (['--simulate', '--stow'], ['--stow']):
                    result = subprocess.run(command + operation + stow_modules, cwd=session, capture_output=True, text=True)
                    info(result.stdout + result.stderr)
                    if result.returncode:
                        raise Refused('Échec Stow ; restauration des fichiers sauvegardés.')
            for entry in journal['files']:
                if entry['source'] and digest(Path(entry['source']).read_bytes()) != entry['source_hash']:
                    raise Refused('Source modifiée pendant le déploiement : ' + entry['source'])
                if not matches(Path(entry['target']), wanted(entry)):
                    raise Refused('Vérification après déploiement impossible : ' + entry['target'])
            validate_zsh(journal)
            journal['status'] = 'ready'
            write_journal(session, journal)
        except BaseException:
            try:
                restore_files(session, journal)
            except BaseException as recovery:
                info('Restauration incomplète : ' + str(recovery) + '. Voir ' + str(session / 'restaurer.sh'))
            raise
        print(session)


def load_session(path):
    session = Path(path).resolve()
    if session.stat().st_uid != os.getuid():
        raise Refused('Session appartenant à un autre utilisateur.')
    journal = json.loads((session / 'journal.json').read_text())
    if journal['uid'] != os.getuid():
        raise Refused('Compte différent de celui du déploiement.')
    return session, journal


def current_shell(user):
    result = subprocess.run(['getent', 'passwd', user], check=True, capture_output=True, text=True)
    return result.stdout.strip().split(':')[-1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    for name in ('preview', 'status', 'deploy'):
        item = sub.add_parser(name)
        item.add_argument('--repo', required=True)
        item.add_argument('--home', required=True)
        item.add_argument('--mode', choices=('copy', 'stow'), default='copy')
        item.add_argument('--packages', required=True)
        item.add_argument('--fzf-source', default='')
        item.add_argument('--replace-commands', choices=('true', 'false'), default='false')
        item.add_argument('--use-theme', choices=('true', 'false'), default='true')
        item.add_argument('--palette', choices=STARSHIP_PALETTES, default='mocha')
        if name == 'deploy':
            item.add_argument('--expected', required=True)
            item.add_argument('--state-root', required=True)
    restore = sub.add_parser('restore')
    restore.add_argument('session')
    mark = sub.add_parser('mark-shell')
    mark.add_argument('session')
    mark.add_argument('--user', required=True)
    mark.add_argument('--old', required=True)
    mark.add_argument('--new', required=True)
    args = parser.parse_args()
    if args.command in ('preview', 'status', 'deploy'):
        deploy(args)
    else:
        session, journal = load_session(args.session)
        if args.command == 'mark-shell':
            journal['shell'] = {'user': args.user, 'old': args.old, 'new': args.new}
            write_journal(session, journal)
            return
        if journal.get('status') == 'restored':
            info('Cette session a déjà été restaurée.')
            return
        info('Fichiers concernés :\n' + '\n'.join(entry['target'] for entry in journal['files'] if entry.get('started')))
        shell = journal.get('shell')
        if shell:
            found = current_shell(shell['user'])
            if found not in (shell['old'], shell['new']):
                raise Refused('Shell changé depuis cette installation ; restauration manuelle requise.')
            info('Ancien shell : ' + shell['old'])
        if input('Restaurer cette session ? Les fichiers modifiés ensuite seront refusés. [o/N] ') not in ('o', 'O', 'oui', 'OUI'):
            raise Refused('Restauration refusée.')
        restore_files(session, journal, finish=False)
        if shell and current_shell(shell['user']) != shell['old']:
            subprocess.run(['chsh', '-s', shell['old']], check=True)
        journal['status'] = 'restored'
        write_journal(session, journal)
        info('Fichiers restaurés. Les paquets, le cache tldr et les téléchargements ne sont pas désinstallés.')


if __name__ == '__main__':
    def interrupted(number, frame):
        raise Refused('Interruption reçue : ' + str(number))
    for number in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, interrupted)
    try:
        main()
    except (Refused, OSError, subprocess.SubprocessError, ValueError, EOFError, KeyboardInterrupt) as error:
        info('ERREUR : ' + str(error))
        sys.exit(1)
CACHYOS_ZSH_PYTHON
    python3 -B -c 'import sys; ENGINE_SOURCE = sys.argv.pop(1); exec(compile(ENGINE_SOURCE, "<moteur-zsh-integre>", "exec"))' "$engine_source" "$@"
}

while (( $# > 0 )); do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --mode|--only|--restore)
            (( $# >= 2 )) && [[ -n "$2" && "$2" != -* ]] || fatal "Valeur manquante pour $1" 2
            case "$1" in
                --mode) MODE="$2" ;;
                --only) ONLY="$2" ;;
                --restore) RESTORE="$2" ;;
            esac
            shift 2 ;;
        --help|-h) show_help; exit 0 ;;
        *) fatal "Argument inconnu : $1" 2 ;;
    esac
done
if [[ -n "$RESTORE" && -n "$MODE$ONLY" ]]; then
    fatal '--restore s’utilise seul.' 2
fi
if [[ -t 0 && -z "$MODE$ONLY$RESTORE" ]]; then INTERACTIVE=true; fi
MODE=${MODE:-copy}
[[ "$MODE" == copy || "$MODE" == stow ]] || fatal 'Mode attendu : copy ou stow.' 2
trap 'bilan_print "$?"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%bCachyOS · Outils et configuration du terminal%b\n' "$BOLD" "$RESET" >&2
if $DRY_RUN; then
    dry 'Aucun sudo nécessaire et aucune modification appliquée.'
elif [[ -n "$RESTORE" ]]; then
    status_line "$BOLD" 'Privilèges' 'Restauration depuis le compte utilisateur, sans sudo.'
else
    status_line "$BOLD" 'Privilèges' 'Lancer sans sudo. Pacman utilisera sudo seulement pour installer des paquets natifs manquants.'
fi
step 1 'Vérifier les prérequis'
[[ $EUID -ne 0 ]] || fatal 'Ne lancez pas ce script avec sudo/root : il configure votre compte personnel.'
cachyos_require || exit 1
command -v python3 >/dev/null 2>&1 || fatal 'Python 3 est requis pour préparer les sauvegardes ; aucun outil installé automatiquement.'
if [[ -n "$RESTORE" ]]; then
    $DRY_RUN && fatal 'Pour restaurer, examiner le journal de la session puis utiliser --restore sans --dry-run.' 2
    info "Session à restaurer : $RESTORE"
    deploy_engine restore "$RESTORE"
    REPORT+=("Restauration terminée : $RESTORE")
    exit 0
fi

# =============================================================================
# Identité et chemins : ne jamais confondre cette machine avec la cible CachyOS
# =============================================================================
[[ -n ${HOME:-} && "$HOME" == /* && -d "$HOME" && -w "$HOME" ]] || fatal 'HOME doit désigner un dossier personnel absolu et accessible.'
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
BACKUP_ROOT="$STATE_HOME/cachyos-zsh/backups"
FZF_TAB_DIR="$DATA_HOME/cachyos-zsh/fzf-tab-$FZF_TAB_VERSION"
for dir in "$CONFIG_HOME" "$STATE_HOME" "$DATA_HOME" "${ZDOTDIR:-$HOME}"; do
    [[ "$dir" == /* ]] || fatal "Chemin absolu requis : $dir"
done
for cmd in pacman getent id mktemp mkdir rm dirname flock; do
    command -v "$cmd" >/dev/null 2>&1 || fatal "Commande requise absente : $cmd. Aucun outil installé automatiquement."
done
check_target() {
    local target="$1" parent
    [[ ! -L "$target" && ( ! -e "$target" || -f "$target" ) ]] || fatal "Cible symbolique ou spéciale refusée : $target"
    parent=$(dirname -- "$target")
    while [[ "$parent" != / ]]; do
        [[ ! -L "$parent" && ( ! -e "$parent" || -d "$parent" ) ]] || fatal "Parent redirigé ou non répertoire : $parent"
        parent=$(dirname -- "$parent")
    done
}
check_target "$FZF_TAB_DIR/fzf-tab.plugin.zsh"
USER_NAME=$(id -un)
USER_ID=$(id -u)
PASSWD_ENTRY=$(getent passwd "$USER_NAME") || fatal 'Impossible de lire le compte utilisateur.'
IFS=: read -r ACCOUNT_NAME _ ACCOUNT_ID _ _ ACCOUNT_HOME OLD_SHELL <<< "$PASSWD_ENTRY"
[[ "$ACCOUNT_NAME" == "$USER_NAME" && "$ACCOUNT_ID" == "$USER_ID" && "$ACCOUNT_HOME" == "$HOME" && "$OLD_SHELL" == /* ]] \
    || fatal 'HOME ou identité ne correspond pas au compte courant.'
ok "Compte : $USER_NAME · Shell de connexion : $OLD_SHELL"
for shell_name in fish zsh; do
    if shell_path=$(type -P "$shell_name"); then
        info "$shell_name disponible : $shell_path"
    else
        info "$shell_name introuvable dans le PATH."
    fi
done

step 2 'Choisir les modules et préparer le plan'
if $INTERACTIVE; then
    info 'Entrée garde le choix par défaut. Tapez q pour quitter.'
    read_choice 'Déploiement [1 = copies, 2 = liens GNU Stow, défaut 1] :'
    case "$CHOICE" in
        ''|1) MODE=copy ;;
        2) MODE=stow ;;
        *) fatal 'Choisissez 1 pour les copies ou 2 pour Stow.' 2 ;;
    esac
    info "Modules disponibles : ${ALL_MODULES[*]}"
    read_choice 'Modules séparés par des virgules [Entrée = tous] :'
    ONLY="$CHOICE"
fi
if [[ -n "$ONLY" ]]; then
    [[ "$ONLY" != *, && "$ONLY" != ,* && "$ONLY" != *,,* ]] || fatal 'Liste de modules mal formée.' 2
    IFS=, read -r -a REQUESTED <<< "$ONLY"
else
    REQUESTED=("${ALL_MODULES[@]}")
fi
SELECTED=()
SELECTION=''
contains() { local needle="$1" item; shift; for item in "$@"; do [[ "$item" == "$needle" ]] && return 0; done; return 1; }
if $INTERACTIVE; then
    if contains starship "${REQUESTED[@]}"; then
        info 'Starship · Catppuccin Powerline'
        printf '  1  Mocha (par défaut)\n  2  Macchiato\n  3  Frappé\n  4  Latte (clair)\n  0  Conserver le thème actuel\n' >&2
        read_choice 'Variante [1] :'
        case "$CHOICE" in
            ''|1) ;;
            2) STARSHIP_PALETTE=macchiato ;;
            3) STARSHIP_PALETTE=frappe ;;
            4) STARSHIP_PALETTE=latte ;;
            0) USE_THEME=false ;;
            *) fatal 'Choisissez une variante de 1 à 4, ou 0 pour garder le thème actuel.' 2 ;;
        esac
    fi
    if contains zsh "${REQUESTED[@]}"; then
        read_choice 'Alias Zsh [1 = raccourcis distincts, 2 = remplacer ls/cat/cp/mv/rm…, défaut 1] :'
        case "$CHOICE" in
            ''|1) ;;
            2) REPLACE_COMMANDS=true ;;
            *) fatal 'Choisissez 1 ou 2 pour les alias.' 2 ;;
        esac
    fi
fi
for module in "${REQUESTED[@]}"; do
    contains "$module" "${ALL_MODULES[@]}" || fatal "Module inconnu : $module" 2
    if [[ "$module" == starship ]] && ! $USE_THEME; then continue; fi
    # Cette boucle évite aussi les doublons de la sélection explicite.
    if [[ -n "$SELECTION" ]] && contains "$module" "${SELECTED[@]}"; then fatal "Module dupliqué : $module" 2; fi
    SELECTED+=("$module")
    SELECTION+="${SELECTION:+,}$module"
done
[[ -n "$SELECTION" ]] || fatal 'Aucun module sélectionné.' 2
if contains starship "${SELECTED[@]}"; then
    REPORT+=("Starship · Catppuccin Powerline · $STARSHIP_PALETTE")
    info "Variante Starship : $STARSHIP_PALETTE"
fi
REPORT+=("Compte : $USER_NAME · Shell initial : $OLD_SHELL" "Mode : $MODE · Modules : $SELECTION")
info "Mode : $MODE · Modules : $SELECTION"
DEPLOY_ARGS=(--repo "$SCRIPT_DIR" --home "$HOME" --mode "$MODE" --packages "$SELECTION"
             --replace-commands "$REPLACE_COMMANDS" --use-theme "$USE_THEME" --palette "$STARSHIP_PALETTE")
# Premier contrôle sans écriture, avant de proposer une installation de paquets.
PLAN_TOKEN=$(deploy_engine preview "${DEPLOY_ARGS[@]}") || fatal 'Plan de configuration refusé.'

# =============================================================================
# Paquets des modules sélectionnés : confirmation, puis confirmation Pacman
# =============================================================================
step 3 'Vérifier les paquets et fzf-tab'
# Préparer aussi Stow en mode copie, sans créer de liens dans ce mode.
PKGS=(git stow)
add_package() { if ! contains "$1" "${PKGS[@]}"; then PKGS+=("$1"); fi; }
for module in "${SELECTED[@]}"; do
    case "$module" in
        zsh)
            for pkg in zsh zsh-completions zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search fzf zoxide; do add_package "$pkg"; done ;;
        delta) add_package git-delta ;;
        yazi) add_package yazi; add_package micro ;;
        tealdeer) add_package tealdeer ;;
        fzf|zoxide|eza) add_package "$module"; add_package zsh ;;
        kitty|foot) add_package "$module"; add_package fontconfig; add_package ttf-jetbrains-mono-nerd ;;
        *) add_package "$module" ;;
    esac
done
if contains zsh "${SELECTED[@]}"; then
    for pkg in fzf-tab zsh-fzf-tab fzf-tab-git; do
        if pacman -Q "$pkg" >/dev/null 2>&1; then FZF_TAB_PACKAGE="$pkg"; break; fi
    done
    if [[ -z "$FZF_TAB_PACKAGE" ]]; then
        for pkg in fzf-tab zsh-fzf-tab fzf-tab-git; do
            if pacman -Si "$pkg" >/dev/null 2>&1; then FZF_TAB_PACKAGE="$pkg"; break; fi
        done
    fi
    if [[ -n "$FZF_TAB_PACKAGE" ]]; then add_package "$FZF_TAB_PACKAGE"; fi
fi
MISSING=()
for pkg in "${PKGS[@]}"; do
    if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        pacman -Si "$pkg" >/dev/null || fatal "Paquet absent des dépôts configurés : $pkg. Aucun recours automatique à l'AUR."
        MISSING+=("$pkg")
    fi
done
if (( ${#MISSING[@]} > 0 )); then
    for pkg in "${MISSING[@]}"; do status_line "$CYAN" 'À installer' "$pkg"; done
    warn "Installation ET mise à jour système proposées : ${MISSING[*]}"
    printf ' sudo pacman -Syu --needed'; printf ' %q' "${MISSING[@]}"; printf '\n'
    warn 'Les paquets et mises à jour ne sont pas annulés par la restauration des configurations.'
else
    ok 'Tous les paquets requis sont déjà installés.'
fi
if contains yazi "${SELECTED[@]}"; then
    REPORT+=('Yazi : Micro par défaut, sauf si EDITOR désigne un autre éditeur disponible.')
fi
if contains zsh "${SELECTED[@]}" && [[ -z "$FZF_TAB_PACKAGE" && ! -d "$FZF_TAB_DIR" ]]; then
    info "fzf-tab proposé séparément : $FZF_TAB_URL ; $FZF_TAB_VERSION ; commit $FZF_TAB_COMMIT ; destination $FZF_TAB_DIR"
    if $DRY_RUN; then REPORT+=("Téléchargement fzf-tab $FZF_TAB_VERSION à confirmer."); fi
fi
if $DRY_RUN; then
    if (( ${#MISSING[@]} > 0 )); then
        REPORT+=("Paquets à installer avec la mise à jour système : ${MISSING[*]}")
    else
        REPORT+=('Paquets requis déjà présents.')
    fi
    if contains tealdeer "${SELECTED[@]}"; then dry 'Cache Tealdeer proposé après le déploiement.'; fi
    if contains zsh "${SELECTED[@]}"; then
        dry "Shell de connexion : $OLD_SHELL. Le passage à Zsh fait l’objet d’un choix après le déploiement."
    fi
    exit 0
fi
if (( ${#MISSING[@]} > 0 )); then
    verifier_depots_stables || fatal 'Dépôts refusés pour la mise à jour native.'
    APPROVED_PACKAGE_CONFIG="$CACHYOS_REPOS|$CACHYOS_PACMAN_CONFIG"
    command -v sudo >/dev/null 2>&1 || fatal 'sudo est requis pour installer les paquets manquants.'
    if ! confirm 'Autorisez-vous ces paquets et la mise à jour complète du système ?'; then
        REPORT+=('Installation des paquets refusée ou confirmation absente.')
        bilan_annule 'Installation des paquets refusée.'
        fatal 'Installation refusée ; configurations conservées.'
    fi
    REPORT+=("Transaction Pacman demandée : ${MISSING[*]}")
    verifier_depots_stables || fatal 'Dépôts modifiés ou refusés.'
    [[ "$APPROVED_PACKAGE_CONFIG" == "$CACHYOS_REPOS|$CACHYOS_PACMAN_CONFIG" ]] || fatal 'Configuration Pacman modifiée depuis le plan.'
    bilan_debut
    sudo pacman -Syu --needed "${MISSING[@]}" || fatal 'Transaction Pacman interrompue ou échouée. Vérifiez son résultat avant de relancer.' "$?"
    for pkg in "${PKGS[@]}"; do pacman -Q "$pkg" >/dev/null || fatal "Paquet toujours absent : $pkg"; done
    for pkg in "${MISSING[@]}"; do status_line "$GREEN" 'Installé' "$pkg"; done
    bilan_action 'Transaction Pacman terminée ; paquets requis présents.'
else
    bilan_ignore 'Paquets requis déjà présents.'
    status_line "$BLUE" 'Déjà présents' "${PKGS[*]}"
    REPORT+=('Paquets requis déjà présents.')
fi
for module in "${SELECTED[@]}"; do
    case "$module" in tealdeer) binary=tldr ;; ripgrep) binary=rg ;; *) binary="$module" ;; esac
    command -v "$binary" >/dev/null 2>&1 || fatal "Commande attendue absente : $binary"
done
if contains yazi "${SELECTED[@]}"; then
    command -v micro >/dev/null 2>&1 || fatal 'Commande attendue absente pour Yazi : micro.'
fi
# Le moteur contrôle toujours les sources Zsh sélectionnées avant application.
if contains zsh "${SELECTED[@]}"; then
# fzf-tab est une extension locale, pas un gestionnaire. Les lectures de Git
# existant désactivent ses verrous optionnels ; aucun pull/update n'est exécuté.
verify_fzf_tab() {
    local directory="$1" head changes
    [[ -d "$directory/.git" && -r "$directory/fzf-tab.plugin.zsh" ]] \
        || fatal "Copie fzf-tab incomplète : $directory"
    head=$(git --no-optional-locks -C "$directory" rev-parse HEAD) || fatal 'Lecture du commit fzf-tab impossible.'
    [[ "$head" == "$FZF_TAB_COMMIT" ]] || fatal 'Version locale de fzf-tab différente ; aucun écrasement automatique.'
    changes=$(git --no-optional-locks -C "$directory" status --porcelain) || fatal 'État de fzf-tab illisible.'
    [[ -z "$changes" ]] || fatal 'Modifications locales dans fzf-tab ; copie conservée sans écrasement.'
    zsh -f -n "$directory/fzf-tab.plugin.zsh"
}
download_fzf_tab() (
    # Ce répertoire temporaire est créé uniquement après la confirmation dédiée.
    # Le trap retire seulement ce répertoire appartenant à cette opération.
    local download_stage
    umask 077
    mkdir -p -- "$(dirname -- "$FZF_TAB_DIR")"
    check_target "$(dirname -- "$FZF_TAB_DIR")/.fzf-tab.lock"
    exec 8>"$(dirname -- "$FZF_TAB_DIR")/.fzf-tab.lock"
    flock -n 8 || fatal 'Un autre téléchargement fzf-tab est en cours.'
    if [[ -d "$FZF_TAB_DIR" ]]; then verify_fzf_tab "$FZF_TAB_DIR"; exit 0; fi
    download_stage=$(mktemp -d "$(dirname -- "$FZF_TAB_DIR")/.fzf-tab-download.XXXXXXXX")
    trap 'rm -rf -- "$download_stage"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    git clone --depth 1 --branch "$FZF_TAB_VERSION" -- "$FZF_TAB_URL" "$download_stage/repo"
    verify_fzf_tab "$download_stage/repo"
    [[ ! -e "$FZF_TAB_DIR" && ! -L "$FZF_TAB_DIR" ]] || fatal 'Une copie fzf-tab est apparue ; installation annulée.'
    mv -- "$download_stage/repo" "$FZF_TAB_DIR"
)
if [[ -n "$FZF_TAB_PACKAGE" ]]; then
    package_files=$(pacman -Ql "$FZF_TAB_PACKAGE") || fatal 'Liste des fichiers fzf-tab illisible.'
    while IFS= read -r package_line; do
        file="${package_line#* }"
        if [[ "$file" == */fzf-tab.plugin.zsh && -f "$file" && -r "$file" ]]; then
            FZF_TAB_SOURCE="$file"
            break
        fi
    done <<< "$package_files"
    [[ -n "$FZF_TAB_SOURCE" ]] || fatal "Le paquet $FZF_TAB_PACKAGE ne fournit pas de fzf-tab.plugin.zsh lisible."
    zsh -f -n "$FZF_TAB_SOURCE"
    REPORT+=("fzf-tab vérifié depuis le paquet $FZF_TAB_PACKAGE.")
else
    command -v git >/dev/null 2>&1 || fatal 'Git est requis pour la copie locale de fzf-tab.'
    if [[ ! -d "$FZF_TAB_DIR" ]]; then
        confirm "Autorisez-vous le téléchargement de fzf-tab $FZF_TAB_VERSION depuis GitHub vers $FZF_TAB_DIR ?" \
            || { bilan_annule 'Téléchargement de fzf-tab refusé.'; fatal 'Téléchargement refusé ; aucune configuration remplacée.'; }
        bilan_debut
        download_fzf_tab
        bilan_action "Copie de fzf-tab téléchargée et vérifiée : $FZF_TAB_DIR"
    else
        verify_fzf_tab "$FZF_TAB_DIR"
        REPORT+=("Copie locale existante de fzf-tab vérifiée : $FZF_TAB_DIR")
    fi
    FZF_TAB_SOURCE="$FZF_TAB_DIR/fzf-tab.plugin.zsh"
fi
fi

# =============================================================================
# Configurations : plan revalidé, sauvegarde et application copy/Stow
# =============================================================================
step 4 'Sauvegarder et déployer les configurations'
DEPLOY_ARGS+=(--fzf-source "$FZF_TAB_SOURCE")
PLAN_TOKEN=$(deploy_engine preview "${DEPLOY_ARGS[@]}") || fatal 'Préparation finale refusée.'
CONFIG_STATUS=$(deploy_engine status "${DEPLOY_ARGS[@]}") || fatal 'Lecture de conformité impossible.'
if [[ "$CONFIG_STATUS" == conforme ]]; then
    bilan_conforme
    bilan_ignore 'Configurations déjà conformes ; aucune nouvelle sauvegarde.'
else
confirm 'Autorisez-vous la sauvegarde puis le déploiement des fichiers annoncés ?' || { bilan_annule 'Déploiement des configurations refusé.'; fatal 'Déploiement refusé ; configurations conservées.'; }
bilan_debut
SESSION=$(deploy_engine deploy "${DEPLOY_ARGS[@]}" --expected "$PLAN_TOKEN" --state-root "$BACKUP_ROOT") \
    || fatal 'Déploiement échoué ; consulter les messages et le dossier de sauvegarde affiché.'
bilan_action "Configurations déployées et vérifiées en mode $MODE."
ok 'Déploiement vérifié.'

fi

# =============================================================================
# Vérification des intégrations, de la police, puis actions facultatives
# =============================================================================
bilan_note 'Rouvrir les terminaux concernés pour vérifier leur rendu et leurs raccourcis.'
step 5 'Vérifier les intégrations et proposer le cache Tealdeer'
if contains delta "${SELECTED[@]}"; then
    GIT_PAGER_EFFECTIVE=$(git config --global --get core.pager) || fatal "Pager Git non confirmé ; voir $SESSION/restaurer.sh"
    [[ "$GIT_PAGER_EFFECTIVE" == delta ]] || fatal "Un réglage prioritaire empêche l'activation de Delta : $GIT_PAGER_EFFECTIVE. Voir $SESSION/restaurer.sh"
    REPORT+=('Pager Git vérifié : Delta.')
fi
if contains kitty "${SELECTED[@]}" || contains foot "${SELECTED[@]}"; then
    FONT_MATCH=$(fc-match -f '%{family}\n' 'JetBrainsMono Nerd Font') || fatal 'Lecture Fontconfig impossible ; configurations sauvegardées.'
    [[ "$FONT_MATCH" == *JetBrainsMono* && ( "$FONT_MATCH" == *Nerd* || "$FONT_MATCH" == *NF* ) ]] \
        || fatal "Police Nerd Font non confirmée par Fontconfig : $FONT_MATCH. Voir $SESSION/restaurer.sh"
    info "Police trouvée : $FONT_MATCH. Rouvrir Kitty et Foot pour utiliser la nouvelle configuration."
    REPORT+=("Police vérifiée : $FONT_MATCH")
fi
if contains tealdeer "${SELECTED[@]}"; then
    info 'Tealdeer : tldr --update télécharge le cache des exemples et peut mettre à jour un cache existant.'
    if confirm 'Autorisez-vous le téléchargement du cache Tealdeer maintenant ?'; then
        bilan_debut
        tldr --update || fatal "Échec du cache Tealdeer ; configurations conservées. Retour arrière : $SESSION/restaurer.sh"
        bilan_action 'Cache Tealdeer mis à jour.'
    else
        info 'Cache Tealdeer conservé ; les exemples peuvent être indisponibles tant que le cache est absent.'
        bilan_ignore 'Mise à jour du cache Tealdeer passée.'
    fi
fi
step 6 'Choisir le shell de connexion'
if contains zsh "${SELECTED[@]}"; then
    ZSH_PATH=$(type -P zsh) || fatal 'Exécutable Zsh introuvable.'
    if [[ "$OLD_SHELL" == "$ZSH_PATH" || ( "${OLD_SHELL##*/}" == zsh && "$OLD_SHELL" -ef "$ZSH_PATH" ) ]]; then
        ok "Zsh est déjà le shell de connexion : $OLD_SHELL"
        bilan_ignore "Shell de connexion conservé : $OLD_SHELL"
    else
        info "Shell actuel : $OLD_SHELL · Remplacement proposé : $ZSH_PATH"
        printf '  Commande     chsh -s %q\n' "$ZSH_PATH" >&2
        info 'Le changement s’applique aux prochaines connexions. Le terminal déjà ouvert continue avec son shell.'
        if confirm 'Remplacer le shell de connexion actuel par Zsh avec chsh ?'; then
            command -v chsh >/dev/null 2>&1 || fatal "chsh absent. Voir $SESSION/restaurer.sh"
            grep -Fx -- "$ZSH_PATH" "$SHELLS_FILE" >/dev/null || fatal "Zsh non déclaré dans $SHELLS_FILE ; shell conservé."
            CURRENT_ENTRY=$(getent passwd "$USER_NAME") || fatal 'Impossible de relire le compte avant chsh.'
            [[ "${CURRENT_ENTRY##*:}" == "$OLD_SHELL" ]] || fatal 'Shell modifié depuis le début ; changement annulé.'
            deploy_engine mark-shell "$SESSION" --user "$USER_NAME" --old "$OLD_SHELL" --new "$ZSH_PATH"
            bilan_debut
            chsh -s "$ZSH_PATH" || fatal "Échec de chsh ; configuration conservée. Voir $SESSION/restaurer.sh"
            NEW_ENTRY=$(getent passwd "$USER_NAME") || fatal 'Impossible de vérifier le shell après chsh.'
            [[ "${NEW_ENTRY##*:}" == "$ZSH_PATH" ]] || fatal "Changement de shell non confirmé. Voir $SESSION/restaurer.sh"
            bilan_action "Shell de connexion changé et vérifié : $OLD_SHELL → $ZSH_PATH"
        else
            bilan_ignore "Shell de connexion conservé : $OLD_SHELL"
        fi
    fi
else
    info 'Module Zsh absent de la sélection.'
    REPORT+=("Shell de connexion conservé : $OLD_SHELL")
fi
