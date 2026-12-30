#!/usr/bin/python3
"""Install the host's development service and encrypted 1Password credential."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

DEPLOYMENT = Path(__file__).resolve().parent
STORE = Path('/etc/hamster-travel/credentials')
TOKEN_REFERENCE = 'op://Private/hamster-travel-dev-service-account/TOKEN'
UNIT = 'hamster-travel-dev.service'


def install(token):
    if os.geteuid() != 0 or not token.strip():
        raise RuntimeError('Installation requires root and a development service-account token.')

    STORE.mkdir(mode=0o755, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.dev-op-install-', dir=STORE) as temporary:
        credential = Path(temporary) / 'dev-op.cred'
        subprocess.run(
            ['/usr/bin/systemd-creds', '--with-key=host', '--name=dev-op-token',
             'encrypt', '-', str(credential)],
            input=token, check=True,
        )
        credential.chmod(0o600)
        for source, target, mode in (
            ('dev-service.py', '/usr/local/libexec/hamster-travel-dev-service', '0755'),
            (f'systemd/{UNIT}', f'/etc/systemd/system/{UNIT}', '0644'),
            ('polkit/hamster-travel-dev.rules', '/etc/polkit-1/rules.d/60-hamster-travel-dev.rules', '0644'),
        ):
            subprocess.run(
                ['/usr/bin/install', '-D', '-o', 'root', '-g', 'root', '-m', mode,
                 str(DEPLOYMENT / source), target],
                check=True,
            )
        os.replace(credential, STORE / credential.name)
    subprocess.run(['/usr/bin/systemctl', 'daemon-reload'], check=True)
    print(f'Installed {UNIT}.')


def main():
    if sys.argv[1:] == ['--install']:
        install(sys.stdin.buffer.read())
    elif not sys.argv[1:] and os.geteuid() != 0:
        token = subprocess.run(
            ['/usr/bin/op', 'read', '--no-newline', TOKEN_REFERENCE],
            stdout=subprocess.PIPE, check=True,
        ).stdout
        subprocess.run(
            ['/usr/bin/pkexec', '/usr/bin/python3', '-I', str(Path(__file__).resolve()), '--install'],
            input=token, check=True,
        )
    else:
        raise RuntimeError('Run the installer as your normal user from a terminal.')


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, OSError, subprocess.SubprocessError):
        print('Development service installation failed. Check 1Password and admin authorization.', file=sys.stderr)
        sys.exit(1)
