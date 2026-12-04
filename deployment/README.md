# Hamster Travel deployment tool

This directory is a self-contained Go module for local production deployment.
It intentionally keeps deployment code and infrastructure templates separate
from the Phoenix/Elixir application tree.

Contents:

- `cmd/hamster-deploy`: CLI entry point;
- `internal/deploy`: deployment transaction and tests;
- `compose.yaml`: production Docker Compose definition;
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
