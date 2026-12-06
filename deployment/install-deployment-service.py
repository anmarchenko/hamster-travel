#!/usr/bin/python3
"""One-time administrative installation of the deployment socket service."""

import argparse
import grp
import os
from pathlib import Path
import pwd
import re
import shutil
import subprocess
import tempfile

REPO = Path(__file__).resolve().parents[1]


def install_file(source, destination, mode, *, replacements=None):
    destination.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=destination.name + '.', dir=destination.parent)
    try:
        with os.fdopen(descriptor, 'wb') as output:
            if replacements:
                text = source.read_text()
                for old, new in replacements.items():
                    text = text.replace(old, new)
                output.write(text.encode())
            else:
                with source.open('rb') as input_file:
                    shutil.copyfileobj(input_file, output)
        os.chown(temporary, 0, 0)
        os.chmod(temporary, mode)
        os.replace(temporary, destination)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check-user', default='marvin')
    parser.add_argument('--binary', type=Path, default=Path('/tmp/hamster-deploy'))
    arguments = parser.parse_args()
    if os.geteuid() != 0:
        raise SystemExit('Run mix deploy.service.install and approve its one-time admin prompt')
    account = pwd.getpwnam(arguments.check_user)
    group = grp.getgrgid(account.pw_gid).gr_name
    if account.pw_uid == 0 or not all(re.fullmatch(r'[a-z_][a-z0-9_-]*\$?', value)
                                      for value in (account.pw_name, group)):
        raise SystemExit('Choose a non-root checks account with a regular Unix user and group name')
    for prerequisite in [arguments.binary, Path('/usr/bin/mise'),
                         Path('/usr/local/libexec/hamster-production-credentials'),
                         Path('/etc/hamster-travel/credentials/deploy-op.cred'),
                         Path('/etc/hamster-travel/credentials/op.json')]:
        if not prerequisite.is_file():
            raise SystemExit(f'Missing prerequisite: {prerequisite}')

    substitutions = {'@CHECK_USER@': account.pw_name, '@CHECK_GROUP@': group}
    install_file(arguments.binary, Path('/usr/local/sbin/hamster-deploy'), 0o755)
    install_file(REPO / 'deployment/deployment_service.py',
                 Path('/usr/local/libexec/hamster-travel-deploy-service'), 0o755)
    units = ['hamster-travel-deploy.socket', 'hamster-travel-deploy@.service']
    for unit in units:
        install_file(REPO / 'deployment/systemd' / unit, Path('/etc/systemd/system') / unit,
                     0o644, replacements=substitutions)
    subprocess.run(['/usr/bin/systemd-analyze', 'verify',
                    *[str(Path('/etc/systemd/system') / unit) for unit in units]], check=True)
    subprocess.run(['/usr/bin/systemctl', 'daemon-reload'], check=True)
    subprocess.run(['/usr/bin/systemctl', 'enable', '--now', 'hamster-travel-deploy.socket'], check=True)
    subprocess.run(['/usr/bin/systemctl', 'restart', 'hamster-travel-deploy.socket'], check=True)
    print(f'Deployment requests are enabled for {account.pw_name} and members of {group}.')
    print('Run mix deploy.run without sudo; it deploys checked GitHub master.')


if __name__ == '__main__':
    main()
