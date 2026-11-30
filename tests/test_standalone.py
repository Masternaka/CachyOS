"""Vérifier les fichiers copiés seuls, sans application de configuration."""
import ast
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from embedded_sources import bilan_source, python_source

ROOT = Path(__file__).resolve().parents[1]


class StandaloneTests(unittest.TestCase):
    def test_every_numbered_script_can_show_help_without_helpers(self):
        scripts = sorted(ROOT.glob('[0-9][0-9] - *.sh'))
        self.assertEqual(len(scripts), 12)
        with tempfile.TemporaryDirectory(prefix="cachyos autonome '") as temp:
            folder = Path(temp)
            home = folder / 'home'
            home.mkdir()
            env = dict(os.environ, HOME=str(home), NO_COLOR='1', PYTHONDONTWRITEBYTECODE='1')
            env.pop('BASH_ENV', None)
            for script in scripts:
                with self.subTest(script=script.name):
                    copy = folder / script.name
                    shutil.copy2(script, copy)
                    result = subprocess.run(['/bin/bash', str(copy), '--help'],
                                            cwd=folder, env=env, text=True,
                                            capture_output=True, timeout=10)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertIn('usage', (result.stdout + result.stderr).lower())
                    self.assertFalse((folder / 'scripts').exists())
            self.assertEqual(list(home.iterdir()), [])

    def test_embedded_bilans_are_consistent(self):
        expected = bilan_source()
        for script in sorted(ROOT.glob('[0-9][0-9] - *.sh')):
            if script.name.startswith('12 '):
                continue
            with self.subTest(script=script.name):
                self.assertEqual(bilan_source(script.name), expected)
                self.assertNotIn('/scripts/bilan.sh', script.read_text())

    def test_python_blocks_parse_and_old_auxiliaries_are_not_required(self):
        for script, delimiter in (('04 - install_zsh.sh', 'CACHYOS_ZSH_PYTHON'),
                                  ('12 - thunar_default.sh', 'CACHYOS_THUNAR_PYTHON')):
            with self.subTest(script=script):
                ast.parse(python_source(script, delimiter))
                text = (ROOT / script).read_text()
                self.assertNotIn('/scripts/zsh_deploy.py', text)
                self.assertNotIn('/scripts/thunar_default.py', text)


if __name__ == '__main__':
    unittest.main()
