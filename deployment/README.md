# Hamster Travel deployment tool

This directory contains the production deployment tooling: a self-contained Go
module, operational Python scripts, and systemd units. It keeps deployment code
and infrastructure templates separate from the Phoenix/Elixir application tree.

Contents:

- `cmd/hamster-deploy`: CLI entry point;
- `internal/deploy`: deployment transaction and tests;
- `compose.yaml`: production Docker Compose definition;
- `deployment_service.py` and `install-service`: the deployment job and installer;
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

One-time installation or upgrade, from a local admin terminal:

```bash
mix deploy.service.install
```

This builds the existing Go deployer and installs a root-owned systemd oneshot
service plus a narrow polkit rule. The rule lets `marvin` start only
`hamster-travel-deploy.service`, without a password. It does not grant sudo or
Docker access. The installer also removes the old socket-based service.

Normal deployment:

```bash
mix deploy.run
```

This calls `systemctl --no-ask-password start hamster-travel-deploy.service` and
waits for the job to finish. View progress with:

```bash
journalctl -fu hamster-travel-deploy.service
```

The job fetches GitHub `master` into a root-owned checkout, pins its commit, then
runs `mix deps.get`, the browser dependency install, and all of `./scripts/check`
as `marvin` in a clean copy. It uses `/home/marvin` and the existing mise tools,
Hex, Rebar, and caches. It does not create another home or reinstall toolchains.
The existing local PostgreSQL on port 6000 and production credentials are reused.

If checks fail, tracked files change, or master advances during checks, the job
stops. Otherwise the existing Go deployer builds that exact root-owned source,
runs migrations and storage verification, checks health, and restores the previous
image on failed cutover. Check processes receive no production credentials.

systemd handles job status, logs, concurrent starts, and continued execution when
an agent disconnects. No custom daemon, socket protocol, or request client is
needed. Local branches and uncommitted changes are never deployment inputs.
Administrative rollback and service upgrades still require admin authentication.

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
