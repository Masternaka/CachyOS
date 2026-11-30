"""Rediriger uniquement les lectures d'OS et verrous vers une fixture isolée."""
from pathlib import Path
import shlex


def isolate_source(source, root):
    root = Path(root)
    os_release = root / 'os-release'
    if not os_release.exists():
        os_release.write_text('ID=cachyos\n')
    quoted = shlex.quote(str(os_release))
    source = source.replace('[[ -r /etc/os-release ]]', '[[ -r ' + quoted + ' ]]')
    source = source.replace('done < /etc/os-release', 'done < ' + quoted)
    source = source.replace(' /etc/os-release ||', ' ' + quoted + ' ||')
    source = source.replace('/var/tmp/cachyos-operation-', str(root / 'cachyos-operation-'))
    return source


def checked_original(script, root):
    path = Path(root) / ('original-' + script.name)
    path.write_text(isolate_source(script.read_text(), root))
    return path
