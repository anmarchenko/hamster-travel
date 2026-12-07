#!/usr/bin/python3
"""Run as a systemd oneshot: check GitHub master as marvin, then deploy it."""

import os
from pathlib import Path
import pwd
import shlex
import subprocess
import tempfile

REPOSITORY = 'https://github.com/anmarchenko/hamster-travel.git'
MASTER = 'refs/heads/master'
STATE = Path('/var/lib/hamster-travel-deploy')
DEPLOYER = '/usr/local/sbin/hamster-deploy'


def command(arguments, *, capture=False, **options):
    arguments = list(map(str, arguments))
    print('$ ' + shlex.join(arguments), flush=True)
    result = subprocess.run(arguments, check=True, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE if capture else None,
                            text=True, **options)
    return result.stdout.strip() if capture else None


def deploy(*, state=STATE, run=command):
    account = pwd.getpwnam('marvin')
    root_environment = {'PATH': '/usr/local/bin:/usr/bin', 'HOME': '/root', 'GIT_TERMINAL_PROMPT': '0'}
    if credentials := os.environ.get('CREDENTIALS_DIRECTORY'):
        root_environment['CREDENTIALS_DIRECTORY'] = credentials
    check_environment = {
        'PATH': '/usr/local/bin:/usr/bin', 'HOME': account.pw_dir,
        'USER': account.pw_name, 'LOGNAME': account.pw_name,
        'LANG': 'C.UTF-8', 'GIT_TERMINAL_PROMPT': '0', 'MIX_ENV': 'test',
    }
    state.mkdir(mode=0o755, parents=True, exist_ok=True)
    source = state / 'source'

    def git(*arguments, capture=False, cwd=source):
        return run(['/usr/bin/git', '-C', cwd, *arguments], capture=capture, env=root_environment)

    if not source.exists():
        run(['/usr/bin/git', 'clone', '--no-checkout', REPOSITORY, source], env=root_environment)
    git('fetch', '--no-tags', 'origin', f'{MASTER}:refs/remotes/origin/master')
    revision = git('rev-parse', '--verify', 'refs/remotes/origin/master^{commit}', capture=True)
    git('checkout', '--force', '--detach', revision)
    git('clean', '-fdx')
    print(f'Checking master {revision}.', flush=True)

    # Root owns the build source. Checks get a separate clean copy, using the existing user home/tools.
    with tempfile.TemporaryDirectory(prefix='checks-', dir=state) as directory:
        checks = Path(directory)
        run(['/usr/bin/git', 'clone', '--no-hardlinks', '--no-checkout', source, checks], env=root_environment)
        git('checkout', '--detach', revision, cwd=checks)
        for root, directories, files in os.walk(checks, followlinks=False):
            for name in directories + files:
                os.lchown(Path(root) / name, account.pw_uid, account.pw_gid)
        os.chown(checks, account.pw_uid, account.pw_gid)
        for arguments in [
            ['mix', 'deps.get'], ['npm', 'ci', '--prefix', 'test/e2e'],
            ['./scripts/check'], ['git', 'diff', '--exit-code', 'HEAD', '--'],
        ]:
            run(['/usr/bin/mise', 'exec', '--', *arguments], cwd=checks, env=check_environment,
                user=account.pw_uid, group=account.pw_gid, extra_groups=[])

    head = git('ls-remote', '--exit-code', REPOSITORY, MASTER, capture=True)
    if head.split() != [revision, MASTER]:
        raise RuntimeError('Master changed during checks; request deployment again')
    print(f'Checks passed; deploying {revision}.', flush=True)
    run([DEPLOYER, 'deploy'], env=dict(root_environment,
                                     HAMSTER_DEPLOY_SOURCE_DIR=str(source),
                                     HAMSTER_DEPLOY_COMPOSE_FILE=str(source / 'deployment/compose.yaml')))
    return revision


if __name__ == '__main__':
    if os.geteuid() != 0:
        raise SystemExit('Run mix deploy.run to request the installed system service')
    deploy()
