#!/usr/bin/python3
"""Socket-activated, fixed-operation deployments of checked GitHub master."""

import argparse
import codecs
import fcntl
import json
import os
from pathlib import Path
import pwd
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile

REPOSITORY = 'https://github.com/anmarchenko/hamster-travel.git'
MASTER = 'refs/heads/master'
STATE = Path('/var/lib/hamster-travel-deploy')
CACHE = Path('/var/cache/hamster-travel-deploy')
LOCK = Path('/run/lock/hamster-travel-deploy-service.lock')
DEPLOYER = '/usr/local/sbin/hamster-deploy'


class Events:
    def __init__(self, connection, journal=sys.stderr):
        self.connection = connection
        self.journal = journal

    def send(self, event):
        if 'output' in event:
            self.journal.write(event['output'])
            self.journal.flush()
        if self.connection is not None:
            try:
                self.connection.sendall((json.dumps(event) + '\n').encode())
            except OSError:
                # A disconnected agent must not interrupt a production cutover.
                self.connection = None

    def write(self, text):
        self.send({'output': text})


def command(arguments, output, *, cwd=None, environment=None, account=None, capture=False):
    output.write('$ ' + shlex.join(map(str, arguments)) + '\n')
    credentials = {}
    if account is not None:
        credentials = {'user': account.pw_uid, 'group': account.pw_gid, 'extra_groups': []}
    with subprocess.Popen(list(map(str, arguments)), cwd=cwd, env=environment,
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          close_fds=True, **credentials) as process:
        decoder = codecs.getincrementaldecoder('utf-8')(errors='replace')
        result = []
        while chunk := process.stdout.read1(8192):
            text = decoder.decode(chunk)
            if capture:
                result.append(text)
            else:
                output.write(text)
        tail = decoder.decode(b'', final=True)
        if capture:
            result.append(tail)
        elif tail:
            output.write(tail)
        status = process.wait()
        if status:
            raise RuntimeError(f'{arguments[0]} failed with exit status {status}')
    return ''.join(result).strip() if capture else None


def own_tree(directory, account):
    for root, directories, files in os.walk(directory, followlinks=False):
        for name in directories + files:
            os.lchown(Path(root) / name, account.pw_uid, account.pw_gid)
    os.chown(directory, account.pw_uid, account.pw_gid)


class MasterDeployment:
    def __init__(self, check_user, *, state=STATE, cache=CACHE, run=command):
        self.account = pwd.getpwnam(check_user)
        if self.account.pw_uid == 0:
            raise RuntimeError('Checks must run as an unprivileged account')
        self.state = state
        self.cache = cache
        self.run = run

    def root_environment(self):
        environment = {'PATH': '/usr/local/bin:/usr/bin', 'HOME': '/root', 'GIT_TERMINAL_PROMPT': '0'}
        if credential_directory := os.environ.get('CREDENTIALS_DIRECTORY'):
            environment['CREDENTIALS_DIRECTORY'] = credential_directory
        return environment

    def check_environment(self):
        home = self.cache / 'home'
        home.mkdir(mode=0o700, exist_ok=True)
        os.chown(home, self.account.pw_uid, self.account.pw_gid)
        user_home = Path(self.account.pw_dir)
        return {
            'PATH': '/usr/local/bin:/usr/bin',
            'HOME': str(home), 'USER': self.account.pw_name, 'LOGNAME': self.account.pw_name,
            'MISE_DATA_DIR': str(user_home / '.local/share/mise'),
            'MISE_CONFIG_DIR': str(user_home / '.config/mise'),
            'MISE_CACHE_DIR': str(home / '.cache/mise'),
            'GIT_TERMINAL_PROMPT': '0', 'MIX_ENV': 'test',
        }

    def deploy(self, output):
        environment = self.root_environment()
        self.state.mkdir(mode=0o755, parents=True, exist_ok=True)
        self.cache.mkdir(mode=0o755, parents=True, exist_ok=True)
        mirror = self.state / 'master.git'

        def root_run(arguments, **options):
            return self.run(arguments, output, environment=environment, **options)

        if not mirror.exists():
            root_run(['/usr/bin/git', 'init', '--bare', mirror])
        root_run(['/usr/bin/git', '-C', mirror, 'fetch', '--force', '--no-tags', REPOSITORY,
                  f'{MASTER}:{MASTER}'])
        revision = root_run(['/usr/bin/git', '-C', mirror, 'rev-parse', '--verify', f'{MASTER}^{{commit}}'],
                            capture=True)
        if not re.fullmatch(r'[0-9a-f]{40}', revision):
            raise RuntimeError('Git returned an invalid master revision')
        output.write(f'Checking GitHub master {revision}.\n')

        # Checks never own the source used by the privileged image build.
        with tempfile.TemporaryDirectory(prefix='release-', dir=self.state) as release_path, \
                tempfile.TemporaryDirectory(prefix='checks-', dir=self.cache) as checks_path:
            release, checks = Path(release_path), Path(checks_path)
            for directory in (release, checks):
                root_run(['/usr/bin/git', 'clone', '--no-hardlinks', '--no-checkout', mirror, directory])
                root_run(['/usr/bin/git', '-C', directory, 'checkout', '--detach', revision])
            own_tree(checks, self.account)
            check_environment = self.check_environment()

            def check_run(arguments):
                return self.run(['/usr/bin/mise', 'exec', '--', *arguments], output, cwd=checks,
                                environment=check_environment, account=self.account)

            check_run(['mix', 'local.hex', '--force'])
            check_run(['mix', 'local.rebar', '--force'])
            check_run(['mix', 'deps.get'])
            check_run(['npm', 'ci', '--prefix', 'test/e2e'])
            check_run(['./scripts/check'])
            check_run(['git', 'diff', '--exit-code', 'HEAD', '--'])

            head = root_run(['/usr/bin/git', 'ls-remote', '--exit-code', REPOSITORY, MASTER], capture=True)
            if head.split() != [revision, MASTER]:
                raise RuntimeError('GitHub master changed while checks ran; request deployment again')
            output.write(f'All checks passed for {revision}; deploying this exact commit.\n')
            deploy_environment = dict(environment,
                                      HAMSTER_DEPLOY_SOURCE_DIR=str(release),
                                      HAMSTER_DEPLOY_COMPOSE_FILE=str(release / 'deployment/compose.yaml'))
            self.run([DEPLOYER, 'deploy'], output, environment=deploy_environment)
        return revision


def handle_connection(connection, workflow, *, lock_path=LOCK, journal=sys.stderr):
    connection.settimeout(10)
    events = Events(connection, journal)
    try:
        with connection.makefile('rb') as request:
            line = request.readline(129)
        if len(line) > 128 or not line.endswith(b'\n') or json.loads(line) != {'action': 'deploy'}:
            raise RuntimeError('Only a deploy request without arguments is accepted')
        with open(lock_path, 'a', encoding='utf-8') as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise RuntimeError('Another deployment is already running') from error
            revision = workflow(events)
        events.send({'result': 'ok', 'revision': revision})
    except (OSError, ValueError, RuntimeError) as error:
        events.write(f'Deployment failed: {error}\n')
        events.send({'result': 'error', 'error': str(error)})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check-user', required=True)
    arguments = parser.parse_args()
    if os.geteuid() != 0:
        raise SystemExit('This entry point is only for the installed system service')
    workflow = MasterDeployment(arguments.check_user)
    # systemd's Accept=yes inetd interface supplies the connected socket on stdin.
    with socket.socket(fileno=os.dup(0)) as connection:
        handle_connection(connection, workflow.deploy)


if __name__ == '__main__':
    main()
