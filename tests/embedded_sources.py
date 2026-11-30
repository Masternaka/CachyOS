"""Lire les moteurs intégrés pour les tester, sans exécuter le lanceur système."""
from pathlib import Path
import sys
import types

ROOT = Path(__file__).resolve().parents[1]
BILAN_START = '# --- Début du bilan intégré ---\n'
BILAN_END = '# --- Fin du bilan intégré ---'


def python_source(script, delimiter):
    text = (ROOT / script).read_text()
    return text.split("<<'" + delimiter + "'", 1)[1].split("\n", 1)[1].split("\n" + delimiter + "\n", 1)[0] + "\n"


def bilan_source(script='01 - systemd_services.sh'):
    text = (ROOT / script).read_text()
    return text.split(BILAN_START, 1)[1].split(BILAN_END, 1)[0]


def load_python(name, script, delimiter):
    source = python_source(script, delimiter)
    module = types.ModuleType(name)
    module.ENGINE_SOURCE = source
    sys.modules[name] = module
    exec(compile(source, str(ROOT / script) + ' (Python intégré)', 'exec'), module.__dict__)
    return module
