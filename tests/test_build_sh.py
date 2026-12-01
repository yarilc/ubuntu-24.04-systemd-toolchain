"""Host unit tests for ubuntu-24.04-systemd-toolchain Containerfile and build.sh."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BUILD_SH = ROOT / 'build.sh'
CONTAINERFILE = ROOT / 'Containerfile'
MULTIARCH_UBUNTU_INDEX = (
    'docker.io/library/ubuntu'
    '@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b'
)
UBUNTU_SNAPSHOT = 'https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/'
SAMPLE_IMAGE_HEX = 'b' * 64
SAMPLE_IMAGE_ID = f'sha256:{SAMPLE_IMAGE_HEX}'


def temp_root():
    for var in ('UBUNTU_TOOLCHAIN_TEST_TMPDIR', 'SANDBOX_TEST_TMPDIR'):
        value = os.environ.get(var, '').strip()
        if value:
            path = Path(value)
            path.mkdir(mode=0o700, parents=True, exist_ok=True)
            return path
    return None


def find_sandbox_container():
    override = os.environ.get('SANDBOX_CONTAINER_DIR', '').strip()
    candidates = [Path(override)] if override else []
    candidates.append(ROOT.parent / 'sandbox-container')
    for candidate in candidates:
        if (candidate / 'setup/toolchains.py').is_file():
            return candidate
    return None


def make_fake_podman(
    work,
    *,
    rootless='true',
    selinux='false',
    build_rc=0,
    inspect_id=SAMPLE_IMAGE_ID,
    inspect_rc=0,
    capture_secret=False,
):
    fake_bin = work / 'fake-bin'
    fake_bin.mkdir(mode=0o700, exist_ok=True)
    log_file = work / 'podman.log'
    secret_log = work / 'secret-check.json'
    for f in (log_file, secret_log):
        if f.exists():
            f.unlink()
    podman = fake_bin / 'podman'
    secret_snippet = ''
    if capture_secret:
        secret_snippet = (
            '    for arg in "$@"; do\n'
            '      case "$arg" in\n'
            '        id=build-ca,src=*)\n'
            '          src=${arg#id=build-ca,src=}\n'
            f'          python3 -c "import json, os, stat, sys; p = sys.argv[1]; d = os.path.dirname(p); '
            f'open(sys.argv[2], \'w\', encoding=\'utf-8\').write(json.dumps({{\'src\': p, \'dir\': d, '
            f'\'file_mode\': stat.S_IMODE(os.stat(p).st_mode), \'dir_mode\': stat.S_IMODE(os.stat(d).st_mode), '
            f'\'bytes\': open(p, \'rb\').read().decode(\'utf-8\')}}))" "$src" {str(secret_log)!r}\n'
            '          ;;\n'
            '      esac\n'
            '    done\n'
        )
    podman.write_text(
        '#!/usr/bin/env bash\n'
        'set -euo pipefail\n'
        f'printf "%s\\n" "$*" >> {str(log_file)!r}\n'
        'case "${1:-}" in\n'
        '  info)\n'
        '    case "$*" in\n'
        f'      *SELinuxEnabled*) echo {selinux!r}; exit 0 ;;\n'
        f'      *) echo {rootless!r}; exit 0 ;;\n'
        '    esac\n'
        '    ;;\n'
        '  build)\n'
        f'{secret_snippet}'
        f'    exit {build_rc}\n'
        '    ;;\n'
        f'  image) echo {inspect_id!r}; exit {inspect_rc} ;;\n'
        'esac\n'
        'exit 1\n',
        encoding='utf-8',
    )
    os.chmod(podman, 0o755)
    ca_file = work / 'ca.pem'
    ca_file.write_text('-----BEGIN CERTIFICATE-----\ntest\n-----END CERTIFICATE-----\n', encoding='utf-8')
    return fake_bin, log_file, ca_file


class ContainerfileTests(unittest.TestCase):
    def test_containerfile_pins_multiarch_ubuntu_index_and_noble_snapshot(self):
        text = CONTAINERFILE.read_text(encoding='utf-8')
        self.assertIn(f'FROM {MULTIARCH_UBUNTU_INDEX}', text)
        self.assertIn(f'URIs: {UBUNTU_SNAPSHOT}', text)
        self.assertIn('--mount=type=secret,id=build-ca,required=true', text)
        self.assertIn('CMD ["/sbin/init"]', text)

    def test_repo_text_files_use_lf_and_no_bom(self):
        patterns = ('.gitignore', '.gitattributes', '.containerignore', 'Containerfile',
                    'build.sh', 'build.ps1', 'README.md', 'tests/*.py', 'tests/*.sh')
        checked = 0
        for pattern in patterns:
            for path in sorted(ROOT.glob(pattern)):
                if not path.is_file():
                    continue
                checked += 1
                raw = path.read_bytes()
                self.assertNotIn(b'\r', raw, f'CRLF found in {path.relative_to(ROOT)}')
                self.assertFalse(raw.startswith(b'\xef\xbb\xbf'), f'UTF-8 BOM found in {path.relative_to(ROOT)}')
        self.assertGreaterEqual(checked, 7)


class BuildShTests(unittest.TestCase):
    def setUp(self):
        root = temp_root()
        self.tmp = tempfile.TemporaryDirectory(
            prefix='ubuntu-tc-test-',
            dir=str(root) if root is not None else None,
        )
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        os.chmod(self.work, 0o700)

    def run_build(self, *args, script=BUILD_SH, env=None, cwd=None):
        run_env = dict(os.environ) if env is None else dict(env)
        return subprocess.run(
            ['bash', str(script), *args],
            cwd=str(cwd or script.parent),
            env=run_env,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def base_env(self, home, fake_bin=None):
        path = os.environ.get('PATH', '/usr/bin:/bin')
        if fake_bin is not None:
            path = f'{fake_bin}:{path}'
        return {'PATH': path, 'HOME': str(home)}

    def test_help_exits_zero(self):
        res = self.run_build('--help')
        self.assertEqual(res.returncode, 0, res.stderr)
        for flag in ('--machine', '--recipe-dir', '--ca-bundle', '--no-register-hint'):
            self.assertIn(flag, res.stdout)

    def test_full_build_stages_ca_writes_recipe_and_cleans_stage_dir(self):
        home = self.work / 'home'
        home.mkdir(mode=0o700)
        fake_bin, log_file, ca_file = make_fake_podman(self.work, capture_secret=True)

        res = self.run_build('--ca-bundle', str(ca_file), env=self.base_env(home, fake_bin))
        self.assertEqual(res.returncode, 0, res.stderr)

        out_dir = home / '.config/ubuntu-24.04-systemd-toolchain'
        recipe_out = out_dir / 'ubuntu-2404-systemd-1.0.0.json'
        self.assertEqual([p.name for p in out_dir.iterdir()], ['ubuntu-2404-systemd-1.0.0.json'])

        recipe = json.loads(recipe_out.read_text(encoding='utf-8'))
        self.assertEqual(recipe['schema'], 2)
        self.assertEqual(recipe['name'], 'ubuntu-2404-systemd')
        self.assertEqual(recipe['version'], '1.0.0')
        self.assertIs(recipe['default'], False)
        self.assertEqual(recipe['images'], [{'local': SAMPLE_IMAGE_ID, 'name': 'localhost/ubuntu-2404-systemd:1.0.0'}])
        self.assertIn('--network=none', recipe['check'])
        self.assertIn('--pull=never', recipe['check'])

        calls = log_file.read_text(encoding='utf-8')
        self.assertNotIn(f'--secret id=build-ca,src={ca_file}', calls)
        self.assertIn('/build-ca.pem', calls)
        self.assertIn('--tag localhost/ubuntu-2404-systemd:1.0.0', calls)

        secret_info = json.loads((self.work / 'secret-check.json').read_text(encoding='utf-8'))
        self.assertEqual(secret_info['bytes'], ca_file.read_text(encoding='utf-8'))
        self.assertEqual(secret_info['file_mode'], 0o400)
        self.assertEqual(secret_info['dir_mode'], 0o700)
        self.assertFalse(Path(secret_info['dir']).exists())

        self.assertIn('--container-toolchain add ' + str(recipe_out), res.stdout)

    def test_selinux_enforcing_labels_build_ca_stage_and_cleans_up(self):
        out_dir = self.work / 'selinux-out'
        fake_bin, log_file, ca_file = make_fake_podman(self.work, selinux='true', capture_secret=True)
        chcon_log = self.work / 'chcon.log'

        (fake_bin / 'stat').write_text('#!/bin/sh\necho "unconfined_u:object_r:user_tmp_t:s0"\n', encoding='utf-8')
        (fake_bin / 'findmnt').write_text('#!/bin/sh\necho "rw,relatime"\n', encoding='utf-8')
        (fake_bin / 'chcon').write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> {str(chcon_log)!r}\nexit 0\n', encoding='utf-8'
        )
        for tool in ('stat', 'findmnt', 'chcon'):
            os.chmod(fake_bin / tool, 0o755)

        res = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), '--no-register-hint',
                             env=self.base_env(self.work, fake_bin))
        self.assertEqual(res.returncode, 0, res.stderr)
        secret_info = json.loads((self.work / 'secret-check.json').read_text(encoding='utf-8'))
        self.assertIn(f'-t container_file_t -l s0 -- {secret_info["dir"]}', chcon_log.read_text(encoding='utf-8'))
        self.assertFalse(Path(secret_info['dir']).exists())

        # Fixed context= mount skips chcon
        chcon_log.unlink()
        (fake_bin / 'findmnt').write_text(
            '#!/bin/sh\necho "rw,context=system_u:object_r:container_file_t:s0"\n', encoding='utf-8'
        )
        res_ctx = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), '--no-register-hint',
                                 env=self.base_env(self.work, fake_bin))
        self.assertEqual(res_ctx.returncode, 0, res_ctx.stderr)
        self.assertFalse(chcon_log.exists())

        # Failing chcon aborts before podman build and removes stage dir
        log_file.unlink()
        (fake_bin / 'findmnt').write_text('#!/bin/sh\necho "rw,relatime"\n', encoding='utf-8')
        (fake_bin / 'chcon').write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> {str(chcon_log)!r}\nexit 1\n', encoding='utf-8'
        )
        res_fail = self.run_build('--recipe-dir', str(self.work / 'selinux-fail'), '--ca-bundle', str(ca_file),
                                  env=self.base_env(self.work, fake_bin))
        self.assertNotEqual(res_fail.returncode, 0)
        self.assertIn('container label', res_fail.stderr)
        self.assertNotIn('build ', log_file.read_text(encoding='utf-8'))
        failed_stage = chcon_log.read_text(encoding='utf-8').strip().split()[-1]
        self.assertFalse(Path(failed_stage).exists())

        # Unverifiable SELinux state fails before building
        fake_bin_bad, log_bad, ca_bad = make_fake_podman(self.work, selinux='invalid')
        res_bad = self.run_build('--recipe-dir', str(self.work / 'selinux-bad'), '--ca-bundle', str(ca_bad),
                                 env=self.base_env(self.work, fake_bin_bad))
        self.assertNotEqual(res_bad.returncode, 0)
        self.assertIn('SELinux', res_bad.stderr)
        self.assertNotIn('build ', log_bad.read_text(encoding='utf-8'))

    def test_refuses_unsupported_engine_root_machine_and_unsafe_paths(self):
        out_dir = self.work / 'bad-out'
        fake_bin, log_file, ca_file = make_fake_podman(self.work)

        # Inside kit refused
        for bad in (ROOT, ROOT / 'nested'):
            res = self.run_build('--recipe-dir', str(bad), '--ca-bundle', str(ca_file),
                                 env=self.base_env(self.work, fake_bin))
            self.assertNotEqual(res.returncode, 0)
            self.assertIn('inside the kit', res.stderr)

        # Symlink target refused
        real_dir = self.work / 'real'
        real_dir.mkdir(mode=0o700)
        link_dir = self.work / 'link'
        link_dir.symlink_to(real_dir)
        res_sym = self.run_build('--recipe-dir', str(link_dir), '--ca-bundle', str(ca_file),
                                 env=self.base_env(self.work, fake_bin))
        self.assertNotEqual(res_sym.returncode, 0)
        self.assertIn('symlink', res_sym.stderr)

        # --machine rejected on Linux
        res_m = self.run_build('--machine', 'my-vm', '--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file),
                               env=self.base_env(self.work, fake_bin))
        self.assertNotEqual(res_m.returncode, 0)
        self.assertIn('macOS', res_m.stderr)

        # CONTAINER_CONNECTION & non-unix CONTAINER_HOST refused
        env_conn = self.base_env(self.work, fake_bin)
        env_conn['CONTAINER_CONNECTION'] = 'remote'
        self.assertNotEqual(
            self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), env=env_conn).returncode, 0
        )
        env_host = self.base_env(self.work, fake_bin)
        env_host['CONTAINER_HOST'] = 'tcp://127.0.0.1:8888'
        self.assertNotEqual(
            self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_file), env=env_host).returncode, 0
        )
        self.assertFalse(log_file.exists())

        # Rootful refused
        fake_rf, log_rf, ca_rf = make_fake_podman(self.work, rootless='false')
        res_rf = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_rf),
                                env=self.base_env(self.work, fake_rf))
        self.assertNotEqual(res_rf.returncode, 0)
        self.assertIn('rootful', res_rf.stderr.lower())
        self.assertNotIn('build ', log_rf.read_text(encoding='utf-8'))

        # Build failure writes nothing
        fake_fail, _, ca_fail = make_fake_podman(self.work, build_rc=1)
        res_bf = self.run_build('--recipe-dir', str(out_dir), '--ca-bundle', str(ca_fail),
                                env=self.base_env(self.work, fake_fail))
        self.assertNotEqual(res_bf.returncode, 0)
        self.assertFalse(out_dir.exists())

    def test_kit_cloned_in_home_uses_tests_as_register_dir(self):
        home = self.work / 'home'
        home.mkdir(mode=0o700)
        fake_bin, _, ca_file = make_fake_podman(self.work)
        kit_copy = home / 'ubuntu-24.04-systemd-toolchain'
        (kit_copy / 'tests').mkdir(parents=True)
        shutil.copy2(BUILD_SH, kit_copy / 'build.sh')
        shutil.copy2(CONTAINERFILE, kit_copy / 'Containerfile')

        res = self.run_build('--ca-bundle', str(ca_file), script=kit_copy / 'build.sh',
                             env=self.base_env(home, fake_bin))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn(f'cd {kit_copy / "tests"} && sandbox-container --container-toolchain add', res.stdout)

    def test_macos_darwin_delegates_build_via_podman_machine_ssh(self):
        home = self.work / 'mac-home'
        home.mkdir(mode=0o700)
        out_dir = self.work / 'mac-out'
        fake_bin = self.work / 'mac-bin'
        fake_bin.mkdir(mode=0o700)
        ssh_log = self.work / 'mac-podman.log'

        fake_uname = fake_bin / 'uname'
        fake_uname.write_text('#!/bin/sh\nif [ "${1:-}" = "-s" ]; then echo Darwin; else echo arm64; fi\n',
                              encoding='utf-8')
        os.chmod(fake_uname, 0o755)

        fake_podman = fake_bin / 'podman'
        fake_podman.write_text(
            '#!/usr/bin/env bash\n'
            'set -euo pipefail\n'
            f'printf "%s\\n" "$*" >> {str(ssh_log)!r}\n'
            'if [ "${1:-}" = "machine" ] && [ "${2:-}" = "inspect" ]; then\n'
            '  [ -z "${CONTAINER_HOST:-}" ] && [ -z "${CONTAINER_CONNECTION:-}" ] || exit 9\n'
            '  printf \'[{"Name":"%s","State":"running","Rootful":false}]\\n\' "$3"\n'
            '  exit 0\n'
            'fi\n'
            'if [ "${1:-}" = "machine" ] && [ "${2:-}" = "ssh" ]; then\n'
            f'  mkdir -p {str(out_dir)!r}\n'
            f'  printf \'{{"schema":2,"name":"ubuntu-2404-systemd","version":"1.0.0","default":false,'
            f'"images":[{{"local":"{SAMPLE_IMAGE_ID}","name":"localhost/ubuntu-2404-systemd:1.0.0"}}],'
            f'"check":["true"],"notes":["n"]}}\\n\' > {str(out_dir / "ubuntu-2404-systemd-1.0.0.json")!r}\n'
            '  exit 0\n'
            'fi\n'
            'exit 1\n',
            encoding='utf-8',
        )
        os.chmod(fake_podman, 0o755)

        env = self.base_env(home, fake_bin)
        env['CONTAINER_HOST'] = 'tcp://127.0.0.1:9999'
        env['SANDBOX_CONTAINER_MACOS_MACHINE'] = 'dev-vm'
        res = self.run_build('--recipe-dir', str(out_dir), env=env)
        self.assertEqual(res.returncode, 0, res.stderr)

        calls = ssh_log.read_text(encoding='utf-8')
        self.assertIn('machine inspect dev-vm', calls)
        self.assertIn('machine ssh dev-vm bash ', calls)
        self.assertIn('--no-register-hint', calls)
        self.assertIn('--container-toolchain add ' + str(out_dir / 'ubuntu-2404-systemd-1.0.0.json'), res.stdout)

        # Stopped machine fails cleanly
        fake_podman.write_text('#!/usr/bin/env bash\nprintf \'[{"Name":"%s","State":"stopped","Rootful":false}]\\n\' "$3"\n',
                               encoding='utf-8')
        res_stop = self.run_build('--recipe-dir', str(self.work / 'mac-stopped'), env=env)
        self.assertNotEqual(res_stop.returncode, 0)
        self.assertIn('stopped', res_stop.stderr)


class SandboxCrossValidationTests(unittest.TestCase):
    def test_generated_recipe_passes_sandbox_container_validation(self):
        sandbox_root = find_sandbox_container()
        if sandbox_root is None:
            self.skipTest('Sibling sandbox-container checkout not found; set SANDBOX_CONTAINER_DIR to cross-validate')
        root = temp_root()
        with tempfile.TemporaryDirectory(prefix='ubuntu-xval-', dir=str(root) if root is not None else None) as raw:
            work = Path(raw)
            os.chmod(work, 0o700)
            home = work / 'home'
            home.mkdir(mode=0o700)
            fake_bin, _, ca_file = make_fake_podman(work)
            kit_copy = home / 'ubuntu-24.04-systemd-toolchain'
            (kit_copy / 'tests').mkdir(parents=True)
            shutil.copy2(BUILD_SH, kit_copy / 'build.sh')
            shutil.copy2(CONTAINERFILE, kit_copy / 'Containerfile')

            env = {'PATH': f"{fake_bin}:{os.environ.get('PATH', '/usr/bin:/bin')}", 'HOME': str(home)}
            res = subprocess.run(
                ['bash', str(kit_copy / 'build.sh'), '--ca-bundle', str(ca_file)],
                cwd=str(kit_copy), env=env, capture_output=True, text=True, timeout=30,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            recipe_out = home / '.config/ubuntu-24.04-systemd-toolchain/ubuntu-2404-systemd-1.0.0.json'

            checker = (
                "import os, sys; from pathlib import Path; "
                "sys.path.insert(0, str(Path(sys.argv[1]) / 'setup')); "
                "import toolchains; "
                "p = Path(sys.argv[2]); "
                "toolchains.check_recipe_location(p, os.environ); "
                "r = toolchains.load_recipe(p); "
                "assert r['name'] == 'ubuntu-2404-systemd' and r['default'] is False"
            )
            xval = subprocess.run(
                [sys.executable, '-I', '-c', checker, str(sandbox_root), str(recipe_out)],
                cwd=str(kit_copy / 'tests'), env=env, capture_output=True, text=True, timeout=30,
            )
            self.assertEqual(xval.returncode, 0, xval.stdout + '\n' + xval.stderr)


class ReadmeTests(unittest.TestCase):
    def test_readme_covers_platforms_multiarch_selinux_and_tests(self):
        text = (ROOT / 'README.md').read_text(encoding='utf-8')
        for expected in (
            'Linux and WSL',
            'Windows (Podman Machine)',
            'macOS (Apple Silicon Podman Machine)',
            'ubuntu@sha256:562111b8',
            '20261125T000000Z',
            'binary-arm64',
            'container_file_t:s0',
            'sandbox-ref-47+',
            'sandbox-ref-48+',
            'podman machine ssh',
            './build.sh',
            '.\\build.ps1',
            '--machine',
            '--ca-bundle',
            '--recipe-dir',
            '--container-toolchain add',
            'tests/smoke-systemd.sh',
            'UBUNTU_TOOLCHAIN_TEST_TMPDIR',
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, text)
        self.assertNotIn('cd ~ &&', text)
        self.assertNotIn('cd "$HOME" &&', text)


if __name__ == '__main__':
    unittest.main()
