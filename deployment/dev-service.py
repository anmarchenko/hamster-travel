#!/usr/bin/python3
"""Resolve the development secrets and start Phoenix as the checkout owner."""

import os
from pathlib import Path
import pwd
import subprocess
import sys
import tempfile

VAULT = 'Hamster Travel Development'
ITEM = 'hamster-travel-dev'
SECRET_NAMES = (
    'AWS_ACCESS_KEY_ID',
    'AWS_SECRET_ACCESS_KEY',
    'OPEN_EXCHANGE_RATES_APP_ID',
    'MAPBOX_ACCESS_TOKEN',
    'GEOAPIFY_API_KEY',
)


def read_secrets(token, runtime_directory):
    with tempfile.TemporaryDirectory(prefix='op.', dir=runtime_directory) as config:
        op_environment = {
            'PATH': '/usr/bin',
            'HOME': config,
            'OP_CONFIG_DIR': config,
            'OP_CACHE': 'false',
            'OP_BIOMETRIC_UNLOCK_ENABLED': 'false',
            'OP_SERVICE_ACCOUNT_TOKEN': token,
        }
        secrets = {}
        for name in SECRET_NAMES:
            result = subprocess.run(
                ['/usr/bin/op', 'read', '--no-newline', f'op://{VAULT}/{ITEM}/{name}'],
                env=op_environment, capture_output=True, text=True, timeout=30, check=False,
            )
            if result.returncode or not result.stdout.strip() or '\0' in result.stdout:
                raise RuntimeError(f'Could not resolve development secret {name} from 1Password.')
            secrets[name] = result.stdout
        return secrets


def main():
    if os.geteuid() != 0:
        raise RuntimeError('The development credential helper must start as root.')

    account = pwd.getpwnam('marvin')
    token_file = Path(os.environ['CREDENTIALS_DIRECTORY']) / 'dev-op-token'
    token = token_file.read_text().strip()
    if not token:
        raise RuntimeError('The development service-account token is empty.')

    environment = {
        'PATH': '/usr/local/bin:/usr/bin',
        'HOME': account.pw_dir,
        'USER': account.pw_name,
        'LOGNAME': account.pw_name,
        'MIX_ENV': 'dev',
        **read_secrets(token, os.environ['RUNTIME_DIRECTORY']),
    }

    # Drop privileges before entering the editable checkout or running its tools.
    os.setgroups([])
    os.setgid(account.pw_gid)
    os.setuid(account.pw_uid)
    os.chdir(Path(account.pw_dir) / 'Projects/hamster-travel')
    os.execve('/usr/bin/mise', ['mise', 'exec', '--', 'mix', 'phx.server'], environment)


if __name__ == '__main__':
    try:
        main()
    except RuntimeError as error:
        print(error, file=sys.stderr)
        sys.exit(1)
    except (OSError, KeyError, ValueError, subprocess.SubprocessError):
        print('Development startup failed. Check the service credential, 1Password connectivity, and checkout.', file=sys.stderr)
        sys.exit(1)
