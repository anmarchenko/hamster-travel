import importlib.machinery
import importlib.util
import io
import json
from pathlib import Path
import socket
import tempfile
import threading
import types
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


def load_module(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    specification = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(specification)
    loader.exec_module(module)
    return module


service = load_module('deployment_service', ROOT / 'deployment/deployment_service.py')
client = load_module('request_deployment', ROOT / 'scripts/request-deployment')
REVISION = 'a' * 40


class FakeCommands:
    def __init__(self, *, failure=None, current_revision=REVISION):
        self.calls = []
        self.failure = failure
        self.current_revision = current_revision

    def __call__(self, arguments, _output, **options):
        arguments = list(map(str, arguments))
        self.calls.append((arguments, options))
        if self.failure and self.failure in arguments:
            raise RuntimeError('command failed')
        if 'rev-parse' in arguments:
            return REVISION
        if 'ls-remote' in arguments:
            return self.current_revision + '\trefs/heads/master'
        return None


class MasterDeploymentTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        self.account = types.SimpleNamespace(pw_name='checks', pw_uid=1000, pw_gid=1000,
                                             pw_dir='/home/checks')
        lookup = patch.object(service.pwd, 'getpwnam', return_value=self.account)
        lookup.start()
        self.addCleanup(lookup.stop)
        for name in ('chown', 'own_tree'):
            target = service.os if name == 'chown' else service
            replacement = patch.object(target, name)
            replacement.start()
            self.addCleanup(replacement.stop)

    def deploy(self, runner):
        workflow = service.MasterDeployment('checks', state=self.directory / 'state',
                                            cache=self.directory / 'cache', run=runner)
        return workflow.deploy(service.Events(None, io.StringIO()))

    def test_only_checked_master_is_deployed_from_a_separate_snapshot(self):
        runner = FakeCommands()
        with patch.dict(service.os.environ, {'HAMSTER_DEPLOY_SOURCE_DIR': '/untrusted',
                                             'E2E_CHROMIUM': '/untrusted/browser',
                                             'CREDENTIALS_DIRECTORY': '/root/credentials'}):
            self.assertEqual(self.deploy(runner), REVISION)
        check_calls = [(args, options) for args, options in runner.calls if 'account' in options]
        self.assertEqual([args[3:] for args, _ in check_calls], [
            ['mix', 'local.hex', '--force'], ['mix', 'local.rebar', '--force'],
            ['mix', 'deps.get'], ['npm', 'ci', '--prefix', 'test/e2e'],
            ['./scripts/check'], ['git', 'diff', '--exit-code', 'HEAD', '--'],
        ])
        for _arguments, options in check_calls:
            self.assertIs(options['account'], self.account)
            self.assertNotIn('CREDENTIALS_DIRECTORY', options['environment'])
            self.assertNotIn('HAMSTER_DEPLOY_SOURCE_DIR', options['environment'])
            self.assertNotIn('E2E_CHROMIUM', options['environment'])
        deploy_args, deploy_options = runner.calls[-1]
        self.assertEqual(deploy_args, [service.DEPLOYER, 'deploy'])
        environment = deploy_options['environment']
        source = environment['HAMSTER_DEPLOY_SOURCE_DIR']
        self.assertNotEqual(source, str(check_calls[0][1]['cwd']))
        self.assertTrue(source.startswith(str(self.directory / 'state' / 'release-')))
        self.assertEqual(environment['HAMSTER_DEPLOY_COMPOSE_FILE'], source + '/deployment/compose.yaml')
        self.assertNotIn('account', deploy_options)
        checkouts = [args for args, _ in runner.calls if 'checkout' in args]
        self.assertEqual(len(checkouts), 2)
        self.assertTrue(all(args[-2:] == ['--detach', REVISION] for args in checkouts))
        fetch = next(args for args, _ in runner.calls if 'fetch' in args)
        self.assertEqual(fetch[-2:], [service.REPOSITORY, 'refs/heads/master:refs/heads/master'])

    def test_failing_checks_never_invoke_the_privileged_deployer(self):
        runner = FakeCommands(failure='./scripts/check')
        with self.assertRaisesRegex(RuntimeError, 'command failed'):
            self.deploy(runner)
        self.assertFalse(any(args[0] == service.DEPLOYER for args, _ in runner.calls))

    def test_changed_master_never_deploys_a_stale_revision(self):
        runner = FakeCommands(current_revision='b' * 40)
        with self.assertRaisesRegex(RuntimeError, 'master changed'):
            self.deploy(runner)
        self.assertFalse(any(args[0] == service.DEPLOYER for args, _ in runner.calls))

    def test_checks_cannot_use_root(self):
        self.account.pw_uid = 0
        with self.assertRaisesRegex(RuntimeError, 'unprivileged'):
            service.MasterDeployment('root')


class ProtocolTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.lock = Path(self.temporary.name) / 'lock'

    def exchange(self, request, workflow):
        agent, server = socket.socketpair()
        agent.settimeout(2)
        with agent, server:
            agent.sendall(request)
            agent.shutdown(socket.SHUT_WR)
            service.handle_connection(server, workflow, lock_path=self.lock, journal=io.StringIO())
            server.shutdown(socket.SHUT_WR)
            with agent.makefile('r') as stream:
                return [json.loads(line) for line in stream]

    def test_requests_cannot_choose_paths_revisions_or_commands(self):
        for payload in [b'{"action":"deploy","source":"/tmp/tree"}\n',
                        b'{"action":"deploy","revision":"' + REVISION.encode() + b'"}\n',
                        b'{"action":"rollback"}\n', b'not-json\n', b'x' * 129 + b'\n']:
            with self.subTest(payload=payload):
                events = self.exchange(payload, lambda _: self.fail('unexpected deployment'))
                self.assertEqual(events[-1]['result'], 'error')

    def test_a_busy_service_rejects_another_deployment(self):
        with self.lock.open('a') as lock:
            service.fcntl.flock(lock, service.fcntl.LOCK_EX | service.fcntl.LOCK_NB)
            events = self.exchange(b'{"action":"deploy"}\n', lambda _: self.fail('unexpected deployment'))
        self.assertEqual(events[-1]['result'], 'error')
        self.assertIn('already running', events[-1]['error'])

    def test_logs_are_encoded_and_success_includes_the_deployed_commit(self):
        def workflow(output):
            output.write('{"result":"ok"}\n')
            return REVISION
        events = self.exchange(b'{"action":"deploy"}\n', workflow)
        self.assertEqual(events, [{'output': '{"result":"ok"}\n'},
                                  {'result': 'ok', 'revision': REVISION}])

    def test_a_disconnected_agent_does_not_cancel_deployment(self):
        agent, server = socket.socketpair()
        agent.sendall(b'{"action":"deploy"}\n')
        agent.close()
        completed = []
        def workflow(output):
            output.write('continuing deployment\n')
            completed.append(True)
            return REVISION
        with server:
            service.handle_connection(server, workflow, lock_path=self.lock, journal=io.StringIO())
        self.assertEqual(completed, [True])

    def request(self, workflow):
        path = str(Path(self.temporary.name) / 'socket')
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
            listener.bind(path)
            listener.listen(1)
            def serve():
                connection, _ = listener.accept()
                with connection:
                    service.handle_connection(connection, workflow, lock_path=self.lock, journal=io.StringIO())
            worker = threading.Thread(target=serve)
            worker.start()
            try:
                output = io.StringIO()
                status = client.request_deployment(path, output)
            finally:
                worker.join(timeout=3)
            self.assertFalse(worker.is_alive())
            return status, output.getvalue()

    def test_unprivileged_client_streams_service_output_and_success(self):
        def workflow(output):
            output.write('Checks passed.\n')
            return REVISION
        status, output = self.request(workflow)
        self.assertEqual(status, 0)
        self.assertIn('Checks passed.', output)
        self.assertIn(REVISION, output)

    def test_client_exits_unsuccessfully_when_service_fails(self):
        def workflow(_output):
            raise RuntimeError('Checks failed')
        status, output = self.request(workflow)
        self.assertEqual(status, 1)
        self.assertIn('Checks failed', output)

    def test_client_requires_an_explicit_final_result(self):
        path = str(Path(self.temporary.name) / 'socket')
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
            listener.bind(path)
            listener.listen(1)
            def serve():
                connection, _ = listener.accept()
                with connection:
                    connection.recv(128)
                    connection.sendall(b'{"output":"Build started\\n"}\n')
            worker = threading.Thread(target=serve)
            worker.start()
            try:
                with self.assertRaisesRegex(RuntimeError, 'before a result'):
                    client.request_deployment(path, io.StringIO())
            finally:
                worker.join(timeout=3)


class CommandTest(unittest.TestCase):
    def test_subprocesses_cannot_inherit_the_request_socket_or_credentials(self):
        process = unittest.mock.MagicMock()
        process.__enter__.return_value = process
        process.stdout.read1.side_effect = [b'check output', b'']
        process.wait.return_value = 0
        account = types.SimpleNamespace(pw_uid=1000, pw_gid=1000)
        with patch.object(service.subprocess, 'Popen', return_value=process) as popen:
            service.command(['checks'], service.Events(None, io.StringIO()),
                            environment={'HOME': '/cache'}, account=account)
        self.assertEqual(popen.call_args.kwargs['stdin'], service.subprocess.DEVNULL)
        self.assertTrue(popen.call_args.kwargs['close_fds'])
        self.assertEqual(popen.call_args.kwargs['extra_groups'], [])
        self.assertEqual(popen.call_args.kwargs['env'], {'HOME': '/cache'})


if __name__ == '__main__':
    unittest.main()
