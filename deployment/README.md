# Hamster Travel deployment tool

This directory contains the production deployment tooling: a self-contained Go
module, operational Python scripts, and systemd units. It keeps deployment code
and infrastructure templates separate from the Phoenix/Elixir application tree.

Contents:

- `cmd/hamster-deploy`: CLI entry point;
- `internal/deploy`: deployment transaction and tests;
- `compose.yaml`: production Docker Compose definition;
- `deployment_service.py` and `install-deployment-service.py`: the deployment socket service and installer;
- `production-credentials.py` and `install-production-credentials.py`: scoped credential handling and setup;
- `systemd/`: system units, with user units in `systemd/user/`;
- `app.env.example` and `database.env.example`: scoped secret templates.

The normal build, test, and installation command from the repository root is:

```bash
mix deploy.build
```

The direct Go commands are:

```bash
go test ./...
go vet ./...
go build -trimpath -o /tmp/hamster-deploy ./cmd/hamster-deploy
sudo install --owner=root --group=root --mode=0755 \
  /tmp/hamster-deploy /usr/local/sbin/hamster-deploy
```

The full installation, routine operation, rollback, and recovery instructions
are stored with the machine-local production infrastructure rather than in this
public repository.

On the production host, the deployer resolves the default app and database
inputs from 1Password through a root-owned helper into temporary files under `/run`.
The helper authenticates with a read-only deployment service account whose token
is protected by systemd credentials. Backup services use a separate service account.
Use `sudo /usr/local/sbin/hamster-deploy check-config` to validate those inputs
without changing containers or displaying resolved values.

## Unattended deployment service

Install or upgrade the service once from the repository:

```bash
mix deploy.service.install
```

This builds and tests the Go deployer, then asks for admin authentication to
install root-owned service code, the deployer, and the systemd socket units.
If the coding environment cannot elevate privileges, build and test there first,
then run the same command in a local terminal to approve installation. Existing
production infrastructure, 1Password deployment credentials, mise toolchains,
and the local test PostgreSQL server on port 6000 must already be configured.
No new secrets or Docker access are given to agents.

After installation, any agent running under `marvin` (or its primary group) can run:

```bash
mix deploy.run
```

The client sends a fixed request over `/run/hamster-travel-deploy.sock` and streams
the result. It never uses sudo or pkexec. The socket is owned by root, with mode
0660 and group `marvin`. The installer supports a different account through
`sudo python3 deployment/install-deployment-service.py --check-user USER` after the binary
has been built. That account's primary group receives socket access.

The root service fetches only `refs/heads/master` from the fixed
`https://github.com/anmarchenko/hamster-travel.git` repository. It pins the resulting
commit, prepares dependencies, and runs all of `./scripts/check` as the checks
account with a separate cache/home and no production credentials. Checks and
image builds use different checkouts; checked code never owns the privileged
build source. Tracked-file changes during checks fail the request. If GitHub
master advances before deployment, the request fails and can be repeated.

After successful checks, the existing Go deployer builds the pinned source,
runs migrations and storage verification, checks local/public health, and restores
the previous image on a failed cutover. Source paths, revisions, command names,
and environment overrides cannot be supplied by a client. A lock rejects
concurrent requests; disconnecting an agent does not interrupt an accepted job.
Service jobs have a 40-minute runtime limit, with time allowed for restoration
when stopping. Persistent caches avoid repeated Hex/npm downloads.

The service uses systemd's
[inetd socket interface](https://www.freedesktop.org/software/systemd/man/latest/systemd.socket.html)
(`Accept=yes`, `StandardInput=socket`). Its code and the deployed source are
root-owned; the requesting agent remains unprivileged. Status and logs:

```bash
systemctl status hamster-travel-deploy.socket
journalctl -u 'hamster-travel-deploy@*'
```

The root worker explicitly retains `CAP_SETUID` and `CAP_SETGID` so it can drop
privileges for checks while keeping `NoNewPrivileges` and seccomp hardening.
Without the explicit ambient capabilities, systemd can remove `CAP_SETUID` from
the worker and launching checks fails with `Operation not permitted`. Unit
changes require another `mix deploy.service.install` from a local admin terminal.

Administrative rollback, configuration recovery, and service installation retain
their existing admin authentication. Normal deployment requests deploy GitHub
master even when made from another branch or a dirty working tree.

## Weekly base image updates

The weekly ChatGPT automation runs from a clean worktree based on
`origin/master`. The script checks stable Elixir and Erlang/OTP releases and
dated slim images for the Debian codename pinned in the Dockerfile. It verifies
the published Linux amd64 builder, runner, and Node tags. A new Debian codename
is a separate Dockerfile change.

Run these from the repository root to update and then verify the pins.

```bash
python3 scripts/update-production-images
python3 scripts/update-production-images --check
git diff --check
```

The automation commits and pushes verified Dockerfile changes. Deployment is
a separate operation.

## Weekly GeoNames refresh

`deployment/systemd/hamster-travel-geonames.timer` runs every Sunday at 04:00
Europe/Berlin, including daylight saving changes. It runs the dev update first;
production starts only if dev succeeds. Missed runs are caught up at boot.

The update upserts countries, regions, cities, and Russian names without deleting
records or changing city IDs. Missing translations preserve existing names.
When GeoNames reuses a region code, the previous region is retained under an
internal code. Cities present in the new dump receive the current region;
cities absent from the dump keep their original region association.
Downloads and per-country writes fail the job on error; already completed
countries remain updated and a retry is safe. A database advisory lock prevents
overlapping imports. Counts before and after the full update are logged.

Production uses a separate, resource-limited Compose container from the deployed
`current` image, checks backup freshness, and holds the deployment lock. It does
not start Phoenix or PDF workers. Deploy the updater with `mix deploy.run` before
enabling the schedule.

```bash
# Manual dev run (no application API credentials required)
./scripts/update-geonames dev

# Install after a successful dev run and deployment
sudo install -m 0644 deployment/systemd/hamster-travel-geonames* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now hamster-travel-geonames.timer

# Run dev, then production immediately; inspect outcomes
sudo systemctl start hamster-travel-geonames-production.service
systemctl list-timers hamster-travel-geonames.timer
journalctl -u hamster-travel-geonames-dev -u hamster-travel-geonames-production
```

The unit templates use this machine's repository path and `marvin` account.
Update both when installing on another host. Disable the timer with
`sudo systemctl disable --now hamster-travel-geonames.timer`.
