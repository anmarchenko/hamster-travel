import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import types
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
specification = importlib.util.spec_from_file_location('deployment_service', ROOT / 'deployment/deployment_service.py')
service = importlib.util.module_from_spec(specification)
specification.loader.exec_module(service)
REVISION = 'a' * 40


class FakeCommands:
    def __init__(self, *, failure=None, current_revision=REVISION):
        self.calls = []
        self.failure = failure
        self.current_revision = current_revision

    def __call__(self, arguments, **options):
        arguments = list(map(str, arguments))
        self.calls.append((arguments, options))
        if self.failure in arguments:
            raise subprocess.CalledProcessError(1, arguments)
        if 'rev-parse' in arguments:
            return REVISION
        if 'ls-remote' in arguments:
            return self.current_revision + '\trefs/heads/master'


class DeploymentTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.state = Path(temporary.name)
        self.account = types.SimpleNamespace(pw_name='marvin', pw_uid=1000, pw_gid=1000, pw_dir='/home/marvin')
        for replacement in [patch.object(service.pwd, 'getpwnam', return_value=self.account),
                            patch.object(service.os, 'chown'), patch.object(service.os, 'lchown')]:
            replacement.start()
            self.addCleanup(replacement.stop)

    def test_existing_user_home_and_tools_check_the_exact_build_revision(self):
        runner = FakeCommands()
        with patch.dict(os.environ, {'CREDENTIALS_DIRECTORY': '/root/credentials',
                                     'HAMSTER_DEPLOY_SOURCE_DIR': '/untrusted'}):
            self.assertEqual(service.deploy(state=self.state, run=runner), REVISION)
        checks = [(args, options) for args, options in runner.calls if 'user' in options]
        self.assertEqual([args[3:] for args, _ in checks], [
            ['mix', 'deps.get'], ['npm', 'ci', '--prefix', 'test/e2e'],
            ['./scripts/check'], ['git', 'diff', '--exit-code', 'HEAD', '--'],
        ])
        for _args, options in checks:
            self.assertEqual(options['user'], 1000)
            self.assertEqual(options['group'], 1000)
            self.assertEqual(options['extra_groups'], [])
            self.assertEqual(options['env']['HOME'], '/home/marvin')
            self.assertNotIn('CREDENTIALS_DIRECTORY', options['env'])
            self.assertNotIn('MIX_HOME', options['env'])
            self.assertNotIn('HEX_HOME', options['env'])
        arguments, options = runner.calls[-1]
        self.assertEqual(arguments, [service.DEPLOYER, 'deploy'])
        self.assertEqual(options['env']['HAMSTER_DEPLOY_SOURCE_DIR'], str(self.state / 'source'))
        self.assertNotEqual(options['env']['HAMSTER_DEPLOY_SOURCE_DIR'], str(checks[0][1]['cwd']))
        checkouts = [args for args, _ in runner.calls if 'checkout' in args]
        self.assertEqual(len(checkouts), 2)
        self.assertTrue(all(args[-1] == REVISION for args in checkouts))

    def test_failed_checks_do_not_deploy(self):
        for failure in ['./scripts/check', 'diff', 'deps.get']:
            with self.subTest(failure=failure):
                runner = FakeCommands(failure=failure)
                with self.assertRaises(subprocess.CalledProcessError):
                    service.deploy(state=self.state, run=runner)
                self.assertFalse(any(args[0] == service.DEPLOYER for args, _ in runner.calls))

    def test_master_advancing_during_checks_does_not_deploy(self):
        runner = FakeCommands(current_revision='b' * 40)
        with self.assertRaisesRegex(RuntimeError, 'Master changed'):
            service.deploy(state=self.state, run=runner)
        self.assertFalse(any(args[0] == service.DEPLOYER for args, _ in runner.calls))


if __name__ == '__main__':
    unittest.main()
