"""Fixtures isolées : aucun Pacman, sudo ou fichier personnel réel n'est utilisé."""
import contextlib
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
from embedded_sources import load_python
engine = load_python('thunar_default', '12 - thunar_default.sh', 'CACHYOS_THUNAR_PYTHON')


class ThunarDefaultTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name).resolve()
        self.config = self.home / ".config"
        self.data = self.home / ".local/share"
        (self.config / "mango/cfg").mkdir(parents=True)
        (self.config / "noctalia").mkdir()
        (self.config / "mango/config.conf").write_text(
            "source = ./cfg/keybinds.conf\nsource_optional = ./noctalia.conf\n")
        self.keys = self.config / "mango/cfg/keybinds.conf"
        self.original = "# Exemple : dolphin\nbind = SUPER, e, spawn, dolphin # Dossiers\n"
        self.keys.write_text(self.original)
        self.noctalia = self.config / "noctalia/config.toml"
        self.noctalia.write_text('[widget.launcher]\nscale = 1.45\n')
        self.mime = self.config / "mimeapps.list"
        self.desktop = self.home / "thunar.desktop"
        self.desktop.write_text("[Desktop Entry]\nName=Thunar\n")
        self.installed = {p: "1.0" for p in (*engine.PACKAGES, "mangowm", "noctalia",
                                             "dolphin", "cachyos-mango-noctalia")}
        self.repos = "cachyos\ncore\nextra"
        self.default = "org.kde.dolphin.desktop"
        self.calls = []
        self.env = patch.dict(os.environ, {"HOME": str(self.home), "XDG_CURRENT_DESKTOP": "mango",
                                           "XDG_CONFIG_HOME": str(self.config),
                                           "XDG_DATA_HOME": str(self.data)}, clear=True)
        self.env.start()
        self.addCleanup(self.env.stop)
        self.desktop_patch = patch.object(engine, "THUNAR_DESKTOP", self.desktop)
        self.desktop_patch.start()
        self.addCleanup(self.desktop_patch.stop)
        self.migration = engine.Migration(self.run_fake)
        self.addCleanup(self.migration.close)
        self.output = contextlib.redirect_stdout(io.StringIO())
        self.output.__enter__()
        self.addCleanup(self.output.__exit__, None, None, None)

    def run_fake(self, *args, capture=True):
        self.calls.append(args)
        if args == ("pacman-conf", "--repo-list"):
            return self.repos
        if args == ("pacman-conf",):
            return self.repos
        if args == ("pacman", "-Q"):
            return "\n".join(f"{p} {v}" for p, v in self.installed.items())
        if args == ("pacman", "-Sl"):
            return "\n".join(f"extra {p} 1.0" for p in engine.PACKAGES + engine.COMPLEMENTS)
        if args == ("xdg-mime", "query", "default", "inode/directory"):
            return self.default
        if args == ("xdg-mime", "default", "thunar.desktop", "inode/directory"):
            self.default = "thunar.desktop"
            self.mime.write_text("[Default Applications]\ninode/directory=thunar.desktop\n")
            return ""
        if args[:4] == ("sudo", "pacman", "-Syu", "--needed"):
            self.installed.update({p.split("/")[-1]: "1.0" for p in args[args.index("--") + 1:]})
            return ""
        self.fail(f"Commande non prévue : {args}")

    def inspect(self):
        return self.migration.inspect(self.home, self.config, self.data)

    def apply(self, plan, answers):
        iterator = iter(answers)
        with patch.object(engine.shutil, "which", return_value="/fixture/sudo"):
            return self.migration.apply(plan, self.home, self.config, self.data,
                                        confirm=lambda prompt: next(iterator))

    def test_preview_is_read_only_and_preserves_comments(self):
        before = sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*"))
        plan = self.inspect()
        self.migration.show(plan)
        self.assertEqual(self.keys.read_text(), self.original)
        self.assertEqual(before, sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*")))
        self.assertEqual(len(plan["edits"]), 1)
        self.assertEqual(plan["edits"][0].after,
                         "# Exemple : dolphin\nbind = SUPER, e, spawn, thunar # Dossiers\n")
        self.assertFalse(any(c[0] == "sudo" or c[:2] == ("xdg-mime", "default") for c in self.calls))

    def test_configuration_keeps_dolphin_and_settings_without_sudo(self):
        self.apply(self.inspect(), ["CONFIGURER"])
        self.assertIn("spawn, thunar", self.keys.read_text())
        self.assertIn("dolphin", self.installed)
        self.assertIn("cachyos-mango-noctalia", self.installed)
        self.assertFalse(any(c[0] == "sudo" for c in self.calls))
        backup = self.migration.snapshot / "fichiers" / str(self.keys).lstrip("/")
        self.assertEqual(backup.read_text(), self.original)
        self.assertIn(str(self.mime), (self.migration.snapshot / "configurations.txt").read_text())

    def test_stow_link_is_preserved_and_target_is_backed_up(self):
        target = self.home / "repo/keybinds.conf"
        target.parent.mkdir()
        self.keys.rename(target)
        self.keys.symlink_to(target)
        self.apply(self.inspect(), ["CONFIGURER"])
        self.assertTrue(self.keys.is_symlink())
        self.assertIn("spawn, thunar", target.read_text())
        backup = self.migration.snapshot / "fichiers" / str(target).lstrip("/")
        self.assertEqual(backup.read_text(), self.original)

    def test_external_symlink_is_refused(self):
        self.keys.unlink()
        self.keys.symlink_to("/etc/passwd")
        with self.assertRaisesRegex(engine.Refusal, "hors du dossier"):
            self.inspect()

    def test_unknown_dolphin_command_is_refused(self):
        self.keys.write_text("bind = SUPER, e, spawn, dolphin --new-window\n")
        with self.assertRaisesRegex(engine.Refusal, "personnalisée"):
            self.inspect()

    def test_missing_required_source_is_refused(self):
        self.keys.unlink()
        with self.assertRaises(engine.Refusal):
            self.inspect()

    def test_unknown_dynamic_source_is_refused(self):
        (self.config / "mango/config.conf").write_text("source = $HOME/other.conf\n")
        with self.assertRaisesRegex(engine.Refusal, "Source MangoWM"):
            self.inspect()

    def test_dolphin_variable_is_refused_instead_of_leaving_a_hidden_launcher(self):
        self.keys.write_text("var = filemanager,dolphin\nbind = SUPER, e, spawn, $filemanager\n")
        with self.assertRaisesRegex(engine.Refusal, "Variable MangoWM"):
            self.inspect()

    def test_noctalia_pinned_id_is_adapted_without_reformatting(self):
        before = '# "dolphin" reste un exemple\npinned = [ "org.kde.dolphin.desktop", "firefox.desktop" ]\n'
        self.noctalia.write_text(before)
        self.apply(self.inspect(), ["CONFIGURER"])
        self.assertEqual(self.noctalia.read_text(), before.replace('"org.kde.dolphin.desktop"', '"thunar.desktop"'))

    def test_unknown_noctalia_command_is_refused(self):
        self.noctalia.write_text('command = "dolphin --new-window"\n')
        with self.assertRaisesRegex(engine.Refusal, "Noctalia personnalisée"):
            self.inspect()

    def test_cancel_does_not_write(self):
        result = self.apply(self.inspect(), [""])
        self.assertIn("Annulé", result)
        self.assertIsNone(self.migration.snapshot)
        self.assertEqual(self.keys.read_text(), self.original)

    def test_changed_config_prevents_application(self):
        plan = self.inspect()
        self.keys.write_text(self.original + "# changement utilisateur\n")
        with self.assertRaisesRegex(engine.Refusal, "plan a changé"):
            self.apply(plan, ["CONFIGURER"])
        self.assertIsNone(self.migration.snapshot)

    def test_mime_change_after_approval_prevents_edits(self):
        plan = self.inspect()
        self.mime.write_text("# nouveau réglage concurrent\n")
        with self.assertRaisesRegex(engine.Refusal, "apparue"):
            self.migration.apply_configs(plan)
        self.assertEqual(self.keys.read_text(), self.original)

    def test_installation_requires_both_confirmations(self):
        del self.installed["thunar"]
        result = self.apply(self.inspect(), ["INSTALLER", ""])
        self.assertIn("Annulé après installation", result)
        self.assertEqual(self.keys.read_text(), self.original)
        self.assertEqual(self.default, "org.kde.dolphin.desktop")
        self.assertIn("dolphin", self.installed)
        self.assertEqual(sum(c[0] == "sudo" for c in self.calls), 1)

    def test_install_and_configure_never_remove_packages(self):
        del self.installed["thunar"]
        self.apply(self.inspect(), ["INSTALLER", "CONFIGURER"])
        self.assertTrue((self.migration.snapshot / "apres-installation/configurations.txt").is_file())
        self.assertEqual(self.default, "thunar.desktop")
        self.assertIn("cachyos-mango-noctalia", self.installed)
        self.assertFalse(any(c[:2] == ("pacman", "-R") or c[:3] == ("sudo", "pacman", "-R") for c in self.calls))

    def test_third_party_repository_is_refused(self):
        del self.installed["thunar"]
        self.repos += "\nmaster-archrepo"
        with self.assertRaisesRegex(engine.Refusal, "tiers"):
            self.inspect()

    def test_preferences_only_do_not_require_official_repositories(self):
        self.repos += "\nthird-party"
        self.apply(self.inspect(), ["CONFIGURER"])
        self.assertFalse(any(c[0] in ("sudo", "pacman-conf") for c in self.calls))

    def test_complements_are_an_explicit_choice(self):
        self.migration = engine.Migration(self.run_fake, complements=True)
        self.addCleanup(self.migration.close)
        plan = self.inspect()
        self.assertEqual(set(plan["missing"]), set(engine.COMPLEMENTS))
        self.apply(plan, ["INSTALLER", "CONFIGURER"])
        self.assertTrue(set(engine.COMPLEMENTS).issubset(self.installed))

    def test_concurrent_execution_is_refused_before_backup(self):
        other = engine.Migration(self.run_fake)
        self.addCleanup(other.close)
        other.lock(self.home)
        with self.assertRaisesRegex(engine.Refusal, "déjà en cours"):
            self.apply(self.inspect(), ["CONFIGURER"])
        self.assertIsNone(self.migration.snapshot)

    def test_already_configured_does_not_create_backup(self):
        self.keys.write_text(self.original.replace("spawn, dolphin", "spawn, thunar"))
        self.default = "thunar.desktop"
        result = self.apply(self.inspect(), [])
        self.assertIn("Déjà conforme", result)
        self.assertIsNone(self.migration.snapshot)


if __name__ == "__main__":
    unittest.main()
