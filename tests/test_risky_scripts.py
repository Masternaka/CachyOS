"""07/08/09/10 : commandes système simulées, écritures limitées aux fixtures.

Ces tests ne valident ni libvirt natif, ni GPG réel, ni les métadonnées ext4.
"""
import errno
import json
import os
from pathlib import Path
import pty
import re
import select
import subprocess
import sys
import tempfile
import time
import unittest

from embedded_sources import load_python
from fixture_support import isolate_source

ROOT = Path(__file__).resolve().parents[1]
FINGERPRINT = 'A' * 40
FAKE = r'''
import json, os, sys, tempfile, shutil
from pathlib import Path
root = Path(os.environ['RELIABILITY_FIXTURE']).resolve()
name, args = Path(sys.argv[0]).name, sys.argv[1:]
state = json.loads((root / 'state.json').read_text())
with (root / 'calls').open('a') as f: f.write(json.dumps([name] + args) + '\n')
def save(): (root / 'state.json').write_text(json.dumps(state))
def safe(path):
    p = Path(path).absolute()
    if not p.is_relative_to(root): raise RuntimeError('Écriture hors fixture refusée : ' + str(p))
    return p
if name == 'sudo': os.execvp(args[0], args)
if name == 'uname': print('Linux x86_64' if '-sm' in args else 'Linux'); sys.exit(0)
if name == 'id': print('fixture' if '-un' in args else '1000'); sys.exit(0)
if name == 'flock': sys.exit(1 if state.get('locked') else 0)
if name == 'mktemp':
    template = args[-1]
    if '-d' in args:
        parent = Path(template).parent
        if parent.is_relative_to(root):
            print(tempfile.mkdtemp(prefix=Path(template).name.split('XXXXXXXX')[0], dir=parent))
        else: print(tempfile.mkdtemp(prefix='snapshot-', dir=root))
    else:
        parent = safe(Path(template).parent); parent.mkdir(parents=True, exist_ok=True)
        fd, p = tempfile.mkstemp(prefix=Path(template).name.split('XXXXXXXX')[0], dir=parent)
        os.close(fd); print(p)
    sys.exit(0)
if name == 'pacman-conf':
    if args == ['GPGDir']: print(root / 'keyring'); sys.exit(0)
    if '--repo-list' in args:
        print('\n'.join(state.get('repos', ['cachyos', 'core', 'extra']))); sys.exit(0)
    if 'Server' in args: print('https://masternaka.github.io/master-archrepo/x86_64'); sys.exit(0)
    if 'SigLevel' in args: print('PackageRequired PackageTrustedOnly DatabaseRequired DatabaseTrustedOnly'); sys.exit(0)
    print('[options]\nSigLevel = Required TrustedOnly'); sys.exit(0)
if name == 'pacman':
    installed = state.get('installed', ['haruna'])
    if args == ['-Q']: print('\n'.join(p + ' 1.0' for p in installed)); sys.exit(0)
    if args in (['-Qq'], ['-Qqe']): print('\n'.join(installed)); sys.exit(0)
    if args[0] == '-T': sys.exit(0)
    if args[0] == '-Sl':
        print('\n'.join('extra ' + p + ' 1.0' for p in ['qemu-full','libvirt','virt-manager','edk2-ovmf','swtpm','dnsmasq','nftables','gufw','firewall-config']))
        sys.exit(0)
    if args[0] == '-Qlq': sys.exit(0)
    if args[0] == '-R':
        if state.get('dependency_block'): sys.exit(1)
        print('\n'.join(p + ' 1.0' for p in args[args.index('--') + 1:])); sys.exit(0)
    if args[0] == '-Rn':
        if state.get('removal_failure'): sys.exit(1)
        state['installed'] = [p for p in installed if p not in args[args.index('--')+1:]]; save()
        if state.get('interrupt_after_remove'):
            import signal
            os.kill(os.getppid(), signal.SIGTERM)
        sys.exit(0)
    if args[0] == '-Syu':
        if state.get('install_failure'): sys.exit(1)
        state['installed'] = sorted(set(installed + [p.split('/')[-1] for p in args[args.index('--')+1:]])); save(); sys.exit(0)
    if args[0] == '-Q': sys.exit(0 if args[-1] in installed else 1)
    sys.exit(0)
if name == 'curl':
    if state.get('download_failure'): sys.exit(1)
    safe(args[args.index('--output')+1]).write_text('fichier simulé'); sys.exit(0)
if name == 'gpg':
    if '--show-keys' in args:
        print('pub:::::::::\nfpr:::::::::' + ('B'*40 if state.get('wrong_key') else 'A'*40) + ':')
    if '--output' in args: safe(args[args.index('--output')+1]).write_text('clé simulée')
    sys.exit(0)
if name == 'gpgv': sys.exit(1 if state.get('bad_signature') else 0)
if name == 'pacman-key': sys.exit(1 if state.get('key_failure') and args[0] == '--lsign-key' else 0)
if name == 'tar':
    if state.get('archive_failure'): sys.exit(1)
    dest = args[args.index('-cpf')+1] if '-cpf' in args else None
    if dest: safe(dest).write_text('archive simulée')
    sys.exit(0)
if name == 'mv':
    source, dest = safe(args[-2]), safe(args[-1])
    if state.get('move_failure') and '/fichiers/' in str(dest): sys.exit(1)
    if source.is_dir() and not source.is_symlink(): shutil.move(str(source), str(dest))
    else: os.replace(source, dest)
    sys.exit(0)
if name == 'cp':
    source, dest = Path(args[-2]), safe(args[-1])
    if source.is_dir() and not source.is_symlink(): shutil.copytree(source, dest, symlinks=True, dirs_exist_ok=True)
    else: shutil.copy2(source, dest, follow_symlinks=False)
    sys.exit(0)
if name == 'stat':
    info = Path(args[-1]).lstat()
    print(str(info.st_dev) if args[args.index('-c')+1] == '%d' else f'{info.st_dev}:{info.st_ino}:{info.st_mode:x}')
    sys.exit(0)
if name == 'systemctl':
    if args[0] == 'show' and len(args)>1 and args[1] in ('ufw.service','firewalld.service'):
        print('LoadState=not-found\nActiveState=inactive\nUnitFileState=disabled'); sys.exit(0)
    if 'Version' in args or '--property=Version' in args: print('260'); sys.exit(0)
    if args[0] == 'show':
        unit = args[1]; modular = unit.startswith(('virtqemu', 'virtnetwork', 'virtstorage'))
        print('ActiveState=' + ('inactive' if modular else state.get('service', 'inactive')))
        print('UnitFileState=' + ('disabled' if modular else state.get('boot', 'disabled'))); sys.exit(0)
    if args[0] == 'is-active': print(state.get('service', 'inactive')); sys.exit(0 if state.get('service') == 'active' else 3)
    if args[0] == 'is-enabled': print(state.get('boot', 'disabled')); sys.exit(0 if state.get('boot') == 'enabled' else 1)
    if args[0] == 'enable': state.update(service='active', boot='enabled'); save()
    sys.exit(0)
if name == 'ip':
    print(json.dumps(state.get('routes', []) if 'route' in args else state.get('addresses', []))); sys.exit(0)
if name == 'virsh':
    a = args[2:] if args[:1] == ['--connect'] else args
    if a[0] in ('list', 'pool-list', 'net-list'): print('default' if a[0] != 'list' else ''); sys.exit(0)
    if a[0] == 'pool-dumpxml': print('<pool type="dir"><name>default</name><target><path>/var/lib/libvirt/images</path></target></pool>'); sys.exit(0)
    if a[0] == 'net-dumpxml': print('<network><name>default</name><forward mode="nat"/><bridge name="virbr0"/><ip address="192.168.122.1" netmask="255.255.255.0"/></network>'); sys.exit(0)
    if a[0] == 'pool-info': print('Persistent: yes\nState: running\nAutostart: yes'); sys.exit(0)
    if a[0] == 'net-info': print('Persistent: yes\nActive: no\nAutostart: no'); sys.exit(0)
    sys.exit(0)
if name in ('virt-manager', 'modprobe'): sys.exit(0)
if name == 'lsblk':
    if '-lpn' in args: print(f'fixture-uuid {root}/device ext4 part 8:1')
    elif 'MAJ:MIN' in args: print('8:1')
    else: print(state.get('label', 'Ancien'))
    sys.exit(0)
if name == 'findmnt':
    if '--mountpoint' in args: print('8:1 ext4 /')
    sys.exit(0)
if name == 'blkid': print('fixture-uuid' if 'UUID' in args else 'ext4'); sys.exit(0)
if name == 'blockdev': print('0'); sys.exit(0)
if name == 'e2label':
    if len(args) > 1: state['label'] = args[-1]; save()
    else: print(state.get('label', 'Ancien'))
    sys.exit(0)
if name == 'mountpoint': sys.exit(0 if state.get('mounted') else 1)
if name == 'mount': state['mounted'] = True; save(); sys.exit(0)
if name == 'umount': state['mounted'] = False; save(); sys.exit(0)
if name == 'find':
    if not state.get('owner_done') and '-printf' in args: sys.stdout.buffer.write(b'1001\0' + b'1001\0' + b'644\0' + b'1\0' + b'document\0')
    if not state.get('owner_done') and '-print0' in args: sys.stdout.buffer.write(str(root / 'home/document').encode() + b'\0')
    if '-execdir' in args: state['owner_done'] = True; save()
    sys.exit(0)
if name == 'xargs':
    sys.stdin.buffer.read()
    if state.get('metadata_failure'): sys.exit(1)
    print('# métadonnées simulées'); sys.exit(0)
if name in ('getfacl','getfattr','chown','findfs'): sys.exit(0)
if name == 'sha256sum':
    import hashlib
    data = Path(args[-1]).read_bytes() if args else sys.stdin.buffer.read()
    print(hashlib.sha256(data).hexdigest() + ('  ' + args[-1] if args else '  -')); sys.exit(0)
sys.exit(9)
'''


class RiskyFixture(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='cachyos-risque-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.home = self.root / 'home'; self.home.mkdir()
        self.bin = self.root / 'bin'; self.bin.mkdir()
        self.config = self.root / 'pacman.conf'; self.config.write_text('[options]\nSigLevel = Required TrustedOnly\n')
        (self.root / 'keyring').mkdir(); (self.root / 'keyring/pubring.gpg').write_text('clé existante')
        (self.root / 'libvirt').mkdir(); (self.root / 'libvirt/existing.conf').write_text('personnel')
        fake = self.bin / 'fake'; fake.write_text('#!' + sys.executable + '\n' + FAKE); fake.chmod(0o755)
        for tool in ('uname','id','flock','mktemp','pacman','pacman-conf','sudo','curl','gpg','gpgv',
                     'pacman-key','tar','mv','cp','stat','systemctl','ip','virsh','virt-manager','modprobe',
                     'lsblk','findmnt','blkid','blockdev','e2label','mountpoint','mount','umount','find',
                     'xargs','getfacl','getfattr','chown','findfs','sha256sum'):
            (self.bin / tool).symlink_to(fake)
        self.state = {'installed':['haruna']}
        self.env = dict(os.environ, RELIABILITY_FIXTURE=str(self.root), HOME=str(self.home),
                        PATH=str(self.bin)+':'+os.environ['PATH'], NO_COLOR='1')
        self.env.pop('BASH_ENV', None)
        self.env.pop('XDG_CONFIG_HOME', None)
        self.write_state()

    def write_state(self): (self.root/'state.json').write_text(json.dumps(self.state))
    def calls(self):
        p = self.root/'calls'
        return [json.loads(x) for x in p.read_text().splitlines()] if p.exists() else []

    def script(self, number):
        original = next(ROOT.glob(number+' - *.sh'))
        source = isolate_source(original.read_text(), self.root)
        source = source.replace('[[ $EUID -eq 0 ]]', '[[ 1 -eq 1 ]]')
        source = source.replace('config=/etc/pacman.conf', 'config='+str(self.config))
        source = source.replace('/etc/libvirt', str(self.root/'libvirt'))
        source = source.replace('RULE=/etc/polkit-1/rules.d/49-cachyos-libvirt.rules', 'RULE='+str(self.root/'polkit.rules'))
        copy = self.root/original.name; copy.write_text(source)
        return copy

    def run_script(self, number, *args, answers=None, path=None):
        self.write_state()
        command = ['/bin/bash', str(path or self.script(number)), *args]
        if answers is None:
            return subprocess.run(command, env=self.env, capture_output=True, text=True, timeout=15)
        master, slave = pty.openpty()
        proc = subprocess.Popen(command, env=self.env, stdin=slave, stdout=slave, stderr=slave)
        os.close(slave)
        os.write(master, answers.encode())
        output = b''; deadline=time.monotonic()+20
        try:
            while time.monotonic()<deadline:
                ready,_,_=select.select([master],[],[],0.1)
                if ready:
                    try: block=os.read(master,65536)
                    except OSError as error:
                        if error.errno != errno.EIO: raise
                        break
                    if not block: break
                    output+=block
                elif proc.poll() is not None: break
            proc.wait(timeout=2)
        finally:
            if proc.poll() is None: proc.kill(); proc.wait()
            os.close(master)
        return subprocess.CompletedProcess(command, proc.returncode, output.decode(errors='replace'), '')


class MasterRepositoryTests(RiskyFixture):
    def test_preview_never_downloads_or_writes_snapshot(self):
        result=self.run_script('08', '--dry-run', FINGERPRINT)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertFalse(any(c[0] in ('curl','gpg','pacman-key','mktemp') for c in self.calls()))
        self.assertEqual(list(self.root.glob('snapshot-*')),[])

    def test_refusal_precedes_network_and_backup(self):
        result=self.run_script('08','--apply',FINGERPRINT,answers='non\n')
        self.assertEqual(result.returncode,0,result.stdout)
        self.assertFalse(any(c[0] in ('curl','pacman-key','mktemp') for c in self.calls()))

    def test_signature_failure_does_not_import_and_keeps_backup(self):
        self.state['bad_signature']=True
        result=self.run_script('08','--apply',FINGERPRINT,answers='APPLIQUER\n')
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(any(c[0]=='pacman-key' for c in self.calls()))
        snapshot=next(self.root.glob('snapshot-*'))
        self.assertTrue((snapshot/'RETOUR-ARRIERE.txt').is_file())
        self.assertEqual(self.config.read_text(),'[options]\nSigLevel = Required TrustedOnly\n')

    def test_key_failure_keeps_keyring_and_config_backups(self):
        self.state['key_failure']=True
        result=self.run_script('08','--apply',FINGERPRINT,answers='APPLIQUER\n')
        self.assertNotEqual(result.returncode,0)
        snapshot=next(self.root.glob('snapshot-*'))
        self.assertTrue((snapshot/'trousseau-avant.tar').is_file())
        self.assertNotIn('[master-archrepo]',self.config.read_text())

    def test_success_adds_only_the_repository_after_checks(self):
        result=self.run_script('08','--apply',FINGERPRINT,answers='APPLIQUER\n')
        self.assertEqual(result.returncode,0,result.stdout)
        self.assertIn('[master-archrepo]',self.config.read_text())
        names=[c[0] for c in self.calls()]
        self.assertLess(names.index('gpgv'),names.index('pacman-key'))
        self.assertFalse(any(c[:2]==['pacman','-Syu'] for c in self.calls()))


class PurgeRecoveryTests(RiskyFixture):
    def setUp(self):
        super().setUp()
        self.settings=self.home/'.config/haruna'; self.settings.mkdir(parents=True)
        (self.settings/'settings.ini').write_text('réglage personnel')

    def test_preview_has_no_purge_or_backup(self):
        result=self.run_script('09','--dry-run','--pacman','haruna','--config','haruna')
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertTrue(self.settings.exists())
        self.assertEqual(list(self.home.glob('.cachyos-purge.*')),[])

    def test_dependency_refusal_does_not_move_settings(self):
        self.state['dependency_block']=True
        result=self.run_script('09','--apply','--pacman','haruna','--config','haruna',answers='PURGER\n')
        self.assertNotEqual(result.returncode,0)
        self.assertTrue(self.settings.exists())

    def test_failed_removal_leaves_original_settings_and_recovery(self):
        self.state['removal_failure']=True
        result=self.run_script('09','--apply','--pacman','haruna','--config','haruna',answers='PURGER\n')
        self.assertNotEqual(result.returncode,0)
        self.assertTrue(self.settings.exists())
        snapshot=next(self.home.glob('.cachyos-purge.*'))
        self.assertTrue((snapshot/'avant-personnel/.config/haruna/settings.ini').is_file())
        self.assertTrue((snapshot/'restaurer.sh').is_file())

    def test_success_and_restore_do_not_overwrite_existing_destinations(self):
        result=self.run_script('09','--apply','--pacman','haruna','--config','haruna',answers='PURGER\n')
        self.assertEqual(result.returncode,0,result.stdout)
        snapshot=next(self.home.glob('.cachyos-purge.*'))
        self.assertFalse(self.settings.exists())
        restored=self.run_script('09',answers='RESTAURER\n',path=snapshot/'restaurer.sh')
        self.assertEqual(restored.returncode,0,restored.stdout)
        self.assertEqual((self.settings/'settings.ini').read_text(),'réglage personnel')
        again=self.run_script('09',answers='RESTAURER\n',path=snapshot/'restaurer.sh')
        self.assertNotEqual(again.returncode,0)
        self.assertEqual((self.settings/'settings.ini').read_text(),'réglage personnel')

    def test_signal_after_removal_preserves_recoverable_settings(self):
        self.state['interrupt_after_remove'] = True
        result = self.run_script('09', '--apply', '--pacman', 'haruna', '--config', 'haruna', answers='PURGER\n')
        self.assertEqual(result.returncode, 143, result.stdout)
        self.assertTrue((self.settings/'settings.ini').is_file())
        self.assertTrue(any(self.home.glob('.cachyos-purge.*/restaurer.sh')))

    def test_move_failure_preserves_original_and_initial_copy(self):
        self.state['move_failure']=True
        result=self.run_script('09','--apply','--pacman','haruna','--config','haruna',answers='PURGER\n')
        self.assertNotEqual(result.returncode,0)
        self.assertTrue((self.settings/'settings.ini').is_file())
        self.assertTrue(any(p.is_file() for p in self.home.glob('.cachyos-purge.*/avant-personnel/.config/haruna/settings.ini')))


class FirewallPackagePlanTests(RiskyFixture):
    def test_gui_installation_uses_pinned_target_and_native_confirmations(self):
        result = self.run_script('02', answers='0\n1\no\n')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn(['pacman','-Syu','--needed','--','extra/gufw'], self.calls())
        self.assertFalse(any('--noconfirm' in c for c in self.calls()))

    def test_gui_refusal_does_not_start_transaction(self):
        result = self.run_script('02', answers='0\n1\nnon\n')
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse(any(c[:2] == ['pacman','-Syu'] for c in self.calls()))


class LibvirtXMLTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine=load_python('libvirt_inspection','07 - install_qemu.sh','CACHYOS_LIBVIRT_PYTHON')

    def test_xml_attribute_order_and_quotes_are_not_significant(self):
        xml="<pool extra='yes' type='dir'><name>default</name><target><path>/var/lib/libvirt/images</path></target></pool>"
        self.assertTrue(self.engine.standard_xml('pool',xml))
        self.assertFalse(self.engine.standard_xml('pool',xml.replace('/var/lib/libvirt/images','/personal/images')))

    def test_custom_nat_is_not_managed_as_standard(self):
        xml='<network><name>default</name><forward mode="nat"/><bridge name="virbr0"/><ip address="192.168.122.1"/></network>'
        self.assertTrue(self.engine.standard_xml('network',xml))
        self.assertFalse(self.engine.standard_xml('network',xml.replace('192.168.122.1','10.2.0.1')))

    def test_routes_and_addresses_detect_overlaps(self):
        self.assertTrue(self.engine.network_conflict('[{"dst":"192.168.122.0/24","dev":"eth0"}]','[]'))
        self.assertTrue(self.engine.network_conflict('[]','[{"ifname":"eth0","addr_info":[{"family":"inet","local":"192.168.122.8","prefixlen":24}]}]'))
        self.assertFalse(self.engine.network_conflict('[{"dst":"default","dev":"eth0"}]','[]'))


class QemuPlanTests(RiskyFixture):
    def setUp(self):
        super().setUp()
        self.state['installed']=['qemu-full','libvirt','virt-manager','edk2-ovmf','swtpm','dnsmasq','nftables']

    def test_dry_run_never_uses_sudo_or_changes_units(self):
        result=self.run_script('07','--dry-run')
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertFalse(any(c[0]=='sudo' for c in self.calls()))
        self.assertFalse(any(c[:2]==['systemctl','enable'] for c in self.calls()))

    def test_third_party_repository_blocks_native_plan(self):
        self.state['repos']=['cachyos','extra','third-party']
        result=self.run_script('07','--dry-run')
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(any(c[0]=='sudo' for c in self.calls()))

    def test_refusal_does_not_change_libvirt(self):
        result=self.run_script('07','--no-network',answers='non\n')
        self.assertEqual(result.returncode,0,result.stdout)
        self.assertFalse(any(c[:2]==['systemctl','enable'] for c in self.calls()))

    def test_nat_conflict_prevents_network_start(self):
        self.state['routes']=[{'dst':'192.168.122.0/24','dev':'eth0'}]
        result=self.run_script('07',answers='o\nnon\n')
        self.assertNotEqual(result.returncode,0,result.stdout)
        self.assertFalse(any(c[0]=='virsh' and 'net-start' in c for c in self.calls()))


class DiskSelectionTests(RiskyFixture):
    def setUp(self):
        super().setUp()
        (self.root/'device').write_text('partition factice')
        (self.root/'mnt').mkdir()
        (self.root/'fstab').write_text('# montage existant\n')

    def disk_script(self):
        copy=self.script('10'); source=copy.read_text()
        source=source.replace('export LC_ALL=C PATH=/usr/bin:/bin','export LC_ALL=C')
        source=source.replace('OWNER=gabriel','OWNER=fixture')
        source=re.sub(r'UUIDS=\([\s\S]*?\n\)','UUIDS=(fixture-uuid)',source,count=1)
        source=re.sub(r"LABELS=\([^\n]+\)","LABELS=('Backup Test')",source,count=1)
        source=source.replace('-b "$device"','-f "$device"')
        source=source.replace('"$device" == /dev/*','"$device" == '+str(self.root)+'/*')
        source=source.replace('if (( EUID != 0 )); then','if false; then')
        source=source.replace('/run/cachyos-disk-setup.lock',str(self.root/'disk.lock'))
        source=source.replace('/etc/fstab',str(self.root/'fstab'))
        source=source.replace('/etc/.cachyos-fstab.',str(self.root/'.cachyos-fstab.'))
        source=source.replace('/mnt',str(self.root/'mnt'))
        copy.write_text(source); return copy

    def test_dry_run_does_not_mount_or_change_labels(self):
        result=self.run_script('10','--dry-run',path=self.disk_script())
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertFalse(any(c[0] in ('mount','chown') or (c[0]=='e2label' and len(c)>2) for c in self.calls()))

    def test_refusing_all_operations_creates_no_snapshot(self):
        result=self.run_script('10',answers='non\nnon\nnon\n',path=self.disk_script())
        self.assertEqual(result.returncode,0,result.stdout)
        self.assertFalse(any(c[0] in ('mount','mktemp') for c in self.calls()))

    def test_labels_only_never_mounts_or_changes_ownership(self):
        result=self.run_script('10',answers='o\nnon\nnon\nAPPLIQUER\n',path=self.disk_script())
        self.assertEqual(result.returncode,0,result.stdout)
        self.assertFalse(any(c[0] in ('mount','chown','xargs') for c in self.calls()))
        self.assertEqual(json.loads((self.root/'state.json').read_text())['label'],'Backup Test')

    def test_metadata_failure_precedes_ownership_change(self):
        self.state['metadata_failure']=True
        result=self.run_script('10',answers='non\nnon\no\nAPPLIQUER\n',path=self.disk_script())
        self.assertNotEqual(result.returncode,0)
        self.assertFalse(any(c[0]=='find' and '-execdir' in c for c in self.calls()))
        self.assertFalse(json.loads((self.root/'state.json').read_text()).get('mounted',False))


if __name__ == '__main__': unittest.main()
