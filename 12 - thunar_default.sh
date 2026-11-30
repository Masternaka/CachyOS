#!/usr/bin/env bash
# Thunar par défaut ; Dolphin conservé. Simulation sans écriture par défaut.
# Moteur Python intégré : aucun fichier du dossier scripts/ n'est nécessaire.
set -euo pipefail
# Le code passe en argument, pour garder stdin libre pour les confirmations.
THUNAR_SOURCE=''
IFS= read -r -d '' THUNAR_SOURCE <<'CACHYOS_THUNAR_PYTHON' || [[ -n "$THUNAR_SOURCE" ]]
#!/usr/bin/env python3
"""Utiliser Thunar par défaut sous MangoWM/Noctalia, en conservant Dolphin."""
import argparse
import fcntl
from dataclasses import dataclass
import os
from pathlib import Path
import re
import signal
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile


PACKAGES = ("thunar",)
COMPLEMENTS = (
    "gvfs", "gvfs-smb", "tumbler", "ffmpegthumbnailer",
    "thunar-archive-plugin", "file-roller", "thunar-volman", "catfish",
)
THUNAR_DESKTOP = Path("/usr/share/applications/thunar.desktop")
STABLE_REPO = re.compile(
    r"(?:core|extra|multilib|cachyos|cachyos-(?:v3|v4|znver4)|"
    r"cachyos-(?:core|extra)-(?:v3|v4|znver4))\Z"
)


class Refusal(RuntimeError):
    """Situation nécessitant un examen, avant de poursuivre."""


def command(*args, capture=True):
    result = subprocess.run(args, text=True, capture_output=capture,
                            env={**os.environ, "LC_ALL": "C"})
    if result.returncode:
        raise Refusal(f"Commande refusée ou échouée : {shlex.join(args)}\n"
                      f"{(result.stderr or '').strip()}")
    return result.stdout.strip() if capture else ""


def user_path(path, home):
    resolved = path.resolve()
    if not resolved.is_relative_to(home) or resolved == home:
        raise Refusal(f"Chemin hors du dossier personnel : {path} → {resolved}")
    return resolved


@dataclass(frozen=True)
class Edit:
    path: Path
    before: str
    after: str
    mode: int
    identity: tuple


def read_user_file(path, home):
    actual = user_path(path, home)
    if not actual.is_file() or actual.stat().st_uid != os.getuid():
        raise Refusal(f"Fichier personnel non régulier ou non possédé : {path}")
    return actual, actual.read_text()


def mango_edits(config, home):
    """Suivre les sources littérales du format CachyOS ; refuser les variantes inconnues."""
    root = config / "mango"
    pending = [root / "config.conf"]
    seen, edits = set(), []
    while pending:
        logical = pending.pop()
        actual, before = read_user_file(logical, home)
        if actual in seen:
            continue
        seen.add(actual)
        lines = []
        for line in before.splitlines(keepends=True):
            active = line.split("#", 1)[0].strip()
            if re.match(r"var\s*=", active) and re.search(r"\bdolphin\b", active, re.I):
                raise Refusal(f"Variable MangoWM à adapter manuellement : {logical}: {line.strip()}")
            if re.match(r"source(?:_optional)?\s*=", active):
                source = active.split("=", 1)[1].strip()
                if not source or any(c in source for c in "$~*?[]\"'"):
                    raise Refusal(f"Source MangoWM à examiner manuellement : {line.strip()}")
                path = Path(source)
                path = path if path.is_absolute() else root / path
                if not active.startswith("source_optional") or path.exists() or path.is_symlink():
                    pending.append(path)
            if re.search(r"\bdolphin\b", active, re.I) and re.match(
                    r"(?:bind\w*|exec\w*)\s*=", active):
                pattern = r"(\bspawn\s*,\s*)dolphin(?=\s*(?:#.*)?$)"
                changed, count = re.subn(pattern, r"\1thunar", line)
                if not count:
                    raise Refusal(f"Commande Dolphin personnalisée à adapter : {logical}: {line.strip()}")
                line = changed
            lines.append(line)
        after = "".join(lines)
        if after != before:
            st = actual.stat()
            edits.append(Edit(actual, before, after, stat.S_IMODE(st.st_mode),
                              (st.st_dev, st.st_ino)))
    return edits


def noctalia_edits(config, home):
    """Remplacer seulement les identifiants et commandes exacts connus."""
    edits = []
    for name in ("config.toml", "settings.json", "plugins.json"):
        path = config / "noctalia" / name
        if not path.exists() and not path.is_symlink():
            continue
        actual, before = read_user_file(path, home)
        lines = []
        for line in before.splitlines(keepends=True):
            if not line.lstrip().startswith("#"):
                for old, new in (("org.kde.dolphin.desktop", "thunar.desktop"),
                                 ("org.kde.dolphin", "thunar"), ("dolphin", "thunar")):
                    for quote in ('"', "'"):
                        line = line.replace(quote + old + quote, quote + new + quote)
            lines.append(line)
        after = "".join(lines)
        for line in after.splitlines():
            if not line.lstrip().startswith("#") and re.search(r"\bdolphin\b", line, re.I):
                raise Refusal(f"Référence Noctalia personnalisée à examiner : {path}: {line.strip()}")
        if after != before:
            st = actual.stat()
            edits.append(Edit(actual, before, after, stat.S_IMODE(st.st_mode),
                              (st.st_dev, st.st_ino)))
    return edits


def mime_paths(config, data, desktop):
    names = desktop.split(":") if desktop else []
    if any(not re.fullmatch(r"[A-Za-z0-9_-]+", name) for name in names):
        raise Refusal("XDG_CURRENT_DESKTOP non pris en charge.")
    files = ["mimeapps.list", *(name.lower() + "-mimeapps.list" for name in names)]
    return [base / name for base in (config, data / "applications") for name in files]


class Migration:
    def __init__(self, run=command, complements=False):
        self.run = run
        self.packages = PACKAGES + COMPLEMENTS if complements else PACKAGES
        self.lock_fd = None
        self.snapshot = None
        self.changed = False
        self.actions = []

    def inspect(self, home, config, data):
        installed = dict(line.split(maxsplit=1) for line in self.run("pacman", "-Q").splitlines())
        if not {"mangowm", "noctalia"}.issubset(installed):
            raise Refusal("MangoWM et Noctalia doivent déjà être installés.")
        missing = [p for p in self.packages if p not in installed]
        repos, effective, targets = [], "", []
        if missing:
            repos = self.run("pacman-conf", "--repo-list").splitlines()
            if not repos or not any(r.startswith("cachyos") for r in repos):
                raise Refusal("Aucun dépôt CachyOS détecté.")
            if any(not STABLE_REPO.fullmatch(r) for r in repos):
                raise Refusal("Un dépôt tiers ou de test est activé ; examiner pacman-conf --repo-list.")
            effective = self.run("pacman-conf")
            listing = [line.split() for line in self.run("pacman", "-Sl").splitlines()]
            for package in missing:
                found = next((f"{row[0]}/{row[1]}" for row in listing
                              if len(row) >= 3 and row[1] == package and row[0] in repos), None)
                if not found:
                    raise Refusal(f"Paquet absent des bases locales : {package}. Aucune synchronisation -Sy automatique.")
                targets.append(found)
        edits = mango_edits(config, home) + noctalia_edits(config, home)
        mime = mime_paths(config, data, os.environ.get("XDG_CURRENT_DESKTOP", ""))
        mime_state = []
        for path in mime:
            actual = user_path(path, home)
            if path.exists() or path.is_symlink():
                actual, text = read_user_file(path, home)
                mime_state.append((str(path), str(actual), text))
            else:
                mime_state.append((str(path), str(actual), None))
        old_default = self.run("xdg-mime", "query", "default", "inode/directory")
        return dict(repos=repos, effective=effective, installed=installed,
                    missing=missing, targets=targets, edits=edits,
                    mime=mime_state, default=old_default)

    def show(self, plan):
        print("\n── Plan Thunar par défaut ──")
        if plan["missing"]:
            print("Paquets manquants : " + ", ".join(plan["missing"]))
            print("Installation avec mise à jour complète : sudo pacman -Syu --needed "
                  + " ".join(plan["targets"]))
            print("Sudo sera nécessaire pour cette transaction Pacman.")
        else:
            print("Les paquets demandés sont déjà installés : aucun Pacman en écriture, aucun sudo.")
        print("Réglages personnels à adapter :")
        for edit in plan["edits"]:
            print(f"  {edit.path} (cible réelle, y compris si lien Stow)")
        print(f"Dossiers : {plan['default'] or '(non défini)'} → thunar.desktop")
        print("Noctalia : association XDG et références exactes dans ses fichiers de réglages connus.")
        print("Dolphin, cachyos-mango-noctalia, les thèmes et les services sont conservés.")
        print("Aucun AUR ni nettoyage. Fermer les réglages Noctalia pendant l’application.")

    def backup(self, plan, home):
        os.umask(0o077)
        self.snapshot = Path(tempfile.mkdtemp(prefix=".cachyos-thunar-", dir=home))
        print(f"Sauvegarde : {self.snapshot}", flush=True)
        (self.snapshot / "paquets-avant.txt").write_text(
            "".join(f"{p} {v}\n" for p, v in plan["installed"].items()))
        (self.snapshot / "pacman-conf.txt").write_text(plan["effective"] + "\n")
        self.save_configs(plan)
        recovery = """Retour arrière manuel, après examen de l’état réel

Dolphin et cachyos-mango-noctalia n’ont pas été retirés.
Fermer les réglages Noctalia avant de restaurer des fichiers.
Examiner configurations.txt : chaque fichier est copié sous fichiers/ avec
son chemin absolu privé de la barre initiale. Restaurer uniquement les fichiers
voulus. Les liens Stow ne sont pas remplacés ; leurs cibles réelles sont sauvegardées.
Pour un fichier MIME initialement absent, mettre de côté le nouveau fichier
avant de revenir à l’état initial. Vérifier aussi que les liens pointent encore
vers les cibles sauvegardées. Recharger MangoWM après restauration des raccourcis.

Pour revenir seulement à Dolphin comme application des dossiers :
  xdg-mime default org.kde.dolphin.desktop inode/directory
  xdg-mime query default inode/directory
Cette commande exige que le lanceur Dolphin correspondant soit installé.
L’association précédente était :
""" + (plan["default"] or "(aucune association explicite détectée)") + "\n"
        recovery += """
Thunar et ses compléments restent installés. Aucun nettoyage automatique.
Une éventuelle mise à jour complète ne peut pas être annulée par cette sauvegarde :
elle exige une sauvegarde système ou des archives compatibles pour une restauration.
Si apres-installation/ existe, ce dossier conserve l’état relu après la mise à jour,
juste avant adaptation. La racine de cette sauvegarde garde l’état initial.
"""
        (self.snapshot / "RETOUR-ARRIERE.txt").write_text(recovery)

    def save_configs(self, plan, folder=None):
        folder = folder or self.snapshot
        paths = {str(e.path): e.before for e in plan["edits"]}
        absent = []
        for logical, actual, before in plan["mime"]:
            if before is None:
                absent.append(logical)
            else:
                paths[actual] = before
        for path, text in paths.items():
            destination = folder / "fichiers" / path.lstrip("/")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, destination)
        (folder / "configurations.txt").write_text(
            "\n".join(paths) + "\nInitialement absents :\n" + "\n".join(absent) + "\n")

    def apply_configs(self, plan):
        # Revalider tous les fichiers avant la première écriture.
        for logical, actual, before in plan["mime"]:
            path = Path(logical)
            if str(path.resolve()) != actual:
                raise Refusal(f"Association MIME redirigée depuis l’aperçu : {logical}")
            if before is None:
                if path.exists() or path.is_symlink():
                    raise Refusal(f"Association MIME apparue depuis l’aperçu : {logical}")
            elif path.read_text() != before:
                raise Refusal(f"Association MIME modifiée depuis l’aperçu : {logical}")
        for edit in plan["edits"]:
            st = edit.path.stat()
            if edit.path.is_symlink() or (st.st_dev, st.st_ino) != edit.identity or edit.path.read_text() != edit.before:
                raise Refusal(f"Configuration remplacée depuis l’aperçu : {edit.path}")
        for edit in plan["edits"]:
            # Écriture à travers la cible réelle ; conserver le lien Stow et le mode.
            with tempfile.NamedTemporaryFile(mode="w", dir=edit.path.parent, delete=False) as temp:
                temporary = Path(temp.name)
                try:
                    temp.write(edit.after)
                    temp.flush()
                    os.fchmod(temp.fileno(), edit.mode)
                    os.replace(temporary, edit.path)
                finally:
                    if temporary.exists():
                        temporary.unlink()
            self.actions.append(f"Raccourci/référence adapté : {edit.path}")
        self.run("xdg-mime", "default", "thunar.desktop", "inode/directory", capture=False)
        if self.run("xdg-mime", "query", "default", "inode/directory") != "thunar.desktop":
            raise Refusal("L’association des dossiers n’a pas été confirmée par xdg-mime.")
        self.actions.append("Association inode/directory vérifiée : thunar.desktop")

    def lock(self, home):
        if self.lock_fd is not None:
            return
        path = home / ".cachyos-thunar.lock"
        fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        try:
            info = os.fstat(fd)
            if info.st_uid != os.getuid() or not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                raise Refusal("Verrou Thunar non sûr.")
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise Refusal("Une configuration Thunar est déjà en cours.")
        except BaseException:
            os.close(fd)
            raise
        self.lock_fd = fd

    def close(self):
        if self.lock_fd is not None:
            os.close(self.lock_fd)
            self.lock_fd = None

    def apply(self, plan, home, config, data, confirm=input):
        if "thunar" in plan["installed"] and not THUNAR_DESKTOP.is_file():
            raise Refusal("Le lanceur thunar.desktop est absent.")
        if not plan["missing"] and not plan["edits"] and plan["default"] == "thunar.desktop":
            return "Déjà conforme ; aucune modification"
        current = plan
        if plan["missing"]:
            if not shutil.which("sudo"):
                raise Refusal("sudo est nécessaire pour installer les paquets manquants.")
            if confirm("Taper INSTALLER pour sauvegarder puis installer/mettre à jour : ") != "INSTALLER":
                return "Annulé avant installation"
            self.lock(home)
            if self.inspect(home, config, data) != plan:
                raise Refusal("Le plan a changé depuis la confirmation. Relancer la simulation.")
            self.backup(plan, home)
            self.changed = True
            self.run("sudo", "pacman", "-Syu", "--needed", "--", *plan["targets"], capture=False)
            current = self.inspect(home, config, data)
            if current["missing"]:
                raise Refusal("Un complément Thunar manque après l’installation.")
            if not set(plan["installed"]).issubset(current["installed"]):
                raise Refusal("Des paquets initiaux ont disparu pendant la transaction ; examiner Pacman avant de continuer.")
            self.actions.append("Paquets demandés présents après la transaction Pacman")
            self.show(current)
        if not THUNAR_DESKTOP.is_file():
            raise Refusal("Le lanceur thunar.desktop est absent.")
        if confirm("Taper CONFIGURER pour utiliser Thunar par défaut sans retirer Dolphin : ") != "CONFIGURER":
            return "Annulé après installation ; réglages inchangés" if self.changed else "Annulé avant application"
        self.lock(home)
        if self.inspect(home, config, data) != current:
            raise Refusal("Le plan a changé. Aucune adaptation lancée.")
        if self.snapshot is None:
            self.backup(current, home)
        else:
            folder = self.snapshot / "apres-installation"
            folder.mkdir()
            self.save_configs(current, folder)
        self.changed = True
        self.apply_configs(current)
        final = dict(line.split(maxsplit=1) for line in self.run("pacman", "-Q").splitlines())
        if not set(plan["installed"]).issubset(final):
            raise Refusal("Des paquets initialement présents ont disparu ; examiner la transaction Pacman.")
        if not {"mangowm", "noctalia", "thunar"}.issubset(final):
            raise Refusal("Un composant nécessaire est absent à la vérification finale.")
        (self.snapshot / "paquets-apres.txt").write_text("".join(f"{p} {v}\n" for p, v in final.items()))
        self.actions.append("Paquets initiaux toujours présents, dont Dolphin s’il était installé")
        print("Recharger MangoWM avec ton raccourci habituel, puis vérifier Super+E et l’ouverture des dossiers.")
        return "Thunar défini par défaut ; vérification graphique à effectuer"


class Arguments(argparse.ArgumentParser):
    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"Erreur : {message}\n\n── Bilan de l’opération ──\nRésultat : Échoué\nCode de sortie : 2", file=sys.stderr)
        self.exit(2)


def main():
    parser = Arguments(prog="12 - thunar_default.sh", description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="Aperçu sans écriture ni sudo (défaut).")
    mode.add_argument("--apply", action="store_true", help="Confirmer l’installation éventuelle, puis les réglages.")
    parser.add_argument("--complements", action="store_true", help="Inclure les compléments Thunar du catalogue (facultatif).")
    args = parser.parse_args()
    def interrupted(signum, frame):
        raise KeyboardInterrupt
    for sig in (signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, interrupted)
    migration = Migration(complements=args.complements)
    result, status = "Simulation terminée", 0
    try:
        print("Privilèges : aucun sudo en simulation ; sudo pour Pacman seulement si des paquets manquent.", flush=True)
        if sys.platform != "linux" or os.geteuid() == 0:
            raise Refusal("Lancer depuis le compte normal sur CachyOS, sans sudo.")
        if not re.search(r'^ID=[\"\']?cachyos[\"\']?$', Path("/etc/os-release").read_text(), re.M):
            raise Refusal("Ce script exige CachyOS.")
        for tool in ("pacman", "xdg-mime"):
            if not shutil.which(tool):
                raise Refusal(f"Outil requis absent : {tool}. Aucune installation automatique.")
        home = Path(os.environ["HOME"]).resolve()
        if home == Path("/") or home.stat().st_uid != os.getuid():
            raise Refusal("Dossier personnel non pris en charge.")
        config = Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config")))
        data = Path(os.environ.get("XDG_DATA_HOME", str(home / ".local/share")))
        if not config.is_absolute() or not data.is_absolute():
            raise Refusal("Les chemins XDG doivent être absolus.")
        user_path(config, home)
        user_path(data, home)
        if not os.environ.get("WAYLAND_DISPLAY"):
            raise Refusal("Lancer depuis la session graphique MangoWM concernée.")
        desktops = os.environ.get("XDG_CURRENT_DESKTOP", "").lower().split(":")
        if not desktops or any(name not in ("mango", "mangowm") for name in desktops):
            raise Refusal("XDG_CURRENT_DESKTOP doit identifier MangoWM (mango ou mangowm). Examiner la session avant de continuer.")
        plan = migration.inspect(home, config, data)
        migration.show(plan)
        if args.apply:
            if not sys.stdin.isatty() or not sys.stdout.isatty():
                raise Refusal("Un terminal interactif est obligatoire pour appliquer.")
            result = migration.apply(plan, home, config, data)
        else:
            print("Simulation : aucune écriture, aucun téléchargement, aucun sudo.")
    except (Refusal, OSError, ValueError) as exc:
        print(f"Échec : {exc}", file=sys.stderr)
        result, status = "Échoué ; des changements peuvent subsister" if migration.changed else "Échoué avant application", 1
    except (KeyboardInterrupt, EOFError):
        result, status = "Interrompu ; vérifier les changements éventuels", 130
    finally:
        migration.close()
        print(f"\n── Bilan de l’opération ──\nRésultat : {result}\nCode de sortie : {status}", file=sys.stderr)
        for action in migration.actions:
            print(f"  • {action}", file=sys.stderr)
        if migration.snapshot:
            print(f"Sauvegarde : {migration.snapshot}\nRetour arrière : lire RETOUR-ARRIERE.txt.", file=sys.stderr)
    return status


if __name__ == "__main__":
    raise SystemExit(main())
CACHYOS_THUNAR_PYTHON
exec python3 -B -c "$THUNAR_SOURCE" "$@"
