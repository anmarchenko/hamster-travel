# Hamster Travel

My personal travel planner,

## Run locally

Run the following commands to setup dependencies and create the database:

```bash
mix deps.get
mix setup
```

Sign in to the 1Password CLI with access to the development credentials
referenced in `.env.op`, then start the server:

```bash
mix dev
```

Visit `http://localhost:4000` to start using the app.
Use credentials from `priv/repo/seeds.exs`, for example `bunny@hamsters.test` with password `test1234`.

### Start development remotely

The Linux host can run the Phoenix dev server through systemd so you can start it from Rex while travelling. The service uses the same checkout, database, asset watchers, and loopback port as `mix dev`. Stop an existing `mix dev` process before starting the service.

One-time setup on the Linux host:

1. In 1Password, create a dedicated vault named `Hamster Travel Development`. Add an item named `hamster-travel-dev` with these fields: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `OPEN_EXCHANGE_RATES_APP_ID`, `MAPBOX_ACCESS_TOKEN`, and `GEOAPIFY_API_KEY`. Use keys scoped to development, including an AWS key restricted to the dev bucket. The service uses the dev configuration's default AWS region, `eu-central-1`.
2. Create a 1Password service account with read access to that vault only. Save its token as the `TOKEN` field of `hamster-travel-dev-service-account` in your `Private` vault. Set an expiration that covers your travel plans.
3. From an authorized 1Password CLI terminal on the Linux host, run the installer and approve the admin prompt:

   ```bash
   python3 deployment/install-dev-service.py
   ```

In Rex, start the service and check its logs:

```bash
systemctl --no-ask-password start hamster-travel-dev.service
journalctl -fu hamster-travel-dev.service
```

Once Phoenix is listening, forward port 4000 with Rex. The same systemctl command accepts `stop` and `restart`. Rerun the installer with the updated 1Password item after rotating the token.

The service gives the editable checkout the five development secret values at startup. The root-owned helper keeps the service-account token in its own 1Password lookup process. Anyone who can modify the checkout and trigger a reload can read the development secrets Phoenix received.

### Refresh dev travel data from production

On the machine running both PostgreSQL containers, use a migrated dev database
with the seeded Bunny account. Preview the source counts, then apply the refresh.

```bash
sudo ./scripts/refresh-dev-travel --dry-run
sudo ./scripts/refresh-dev-travel --replace
```

The refresh removes all dev trips, deleted-trip history, and backpacks across all
users. It gives Bunny ownership of the production trips Andrey Marchenko can open
(including public trips) and of the backpacks owned by Andrey or his friends.
Imported trips start with empty participant lists. The refresh skips journals, personal entries, trip covers and entity photo galleries
and strips embedded images from rich text. MCP write receipts are cleared with the replaced data;
OAuth credentials are not copied from production. Dev accounts and logins are preserved.
The dev replacement runs in one transaction.

When adding, removing, or editing a migration, review
`scripts/sql/export-dev-travel.sql` and `scripts/sql/replace-dev-travel.sql`.
Update the SQL for changes to travel data, relationships, or reference tables.
Once reviewed, format the migrations, regenerate the schema lock, and include it
in the same PR.

```bash
./scripts/refresh-dev-travel --print-schema-lock > scripts/sql/dev-travel-schema.lock
./scripts/refresh-dev-travel --check-schema
```

The deployment checks verify the migration file checksums against the lock.
Before proceeding, the refresh compares the applied migration versions on both
databases. Make changes to an already-deployed schema in a new migration so the
refresh can detect them.

## Project checks

Run all checks manually with:

```bash
./scripts/check
```

The script checks formatting, the migration lock, compilation, strict Credo, both
Mix test suites, production assets, JavaScript and deployment service tests, and the Go deployment tool's
tests and vet checks. Set up Mix dependencies, local PostgreSQL on port 6000, the
Go toolchain, and the [Chromium test prerequisites](test/e2e/README.md) before using
it. The checks automatically detect Chromium or Google Chrome, including
`/opt/google/chrome/chrome`. Set `E2E_CHROMIUM` to choose a different executable;
otherwise, Playwright's bundled Chromium is the fallback.

Commits do not run a Git hook. `mix deploy.run` requests deployment through the
local systemd service without an admin prompt. The service fetches GitHub `master`,
runs this script as an unprivileged user, and deploys that exact commit from a
separate checkout only if every check passes. Local edits and branches are never
deployed. See [deployment service setup](deployment/README.md#unattended-deployment-service)
for the one-time installation.

## Run tests

```bash
mix test
```

## Lint

```bash
mix credo --strict
```

Credo also enforces application module placement through
`credo/checks/module_placement.ex`. Only context entry points and explicitly
approved infrastructure modules belong directly in `lib/hamster_travel`.
Context internals must use their context's directory and namespace; shared
helpers use `utilities/` and `HamsterTravel.Utilities`. Register new contexts
or infrastructure exceptions in `.credo.exs`. This check runs with the project
lint commands.

## Context boundaries

[Boundary](https://boundary.hexdocs.pm/Boundary.html) checks module dependencies
when the project compiles. Each context exports its entry point and an explicit
list of schemas. Call other contexts through their entry points; their policy,
query, upload, and other implementation modules remain private. Exporting a
schema also makes its public functions available; these are not struct-only exports.

The web layer may use context APIs, exported data, and shared utilities. It may
use Ecto changesets and type helpers, but cannot access Repo, build Ecto queries,
or call SQL adapters. Domain contexts cannot depend on the web layer. Application
startup has a separate boundary because it must start both layers.

The `HamsterTravelChecks.DataOwnership` Credo check additionally rejects foreign
schemas in queries, Repo writes, and Ecto.Multi operations. It follows static
aliases and local bindings and prohibits raw SQL and string table sources in
contexts. Query composition and association preloads should use the owning
context's public API. The check does not infer arbitrary runtime data flow or
resolve association names to their database tables, so these still need review.
Database advisory locking lives in Repo as shared infrastructure.

Plain alias references are checked as well as function calls. The User schema
has a narrow exception for alias references so its reciprocal Ecto association
metadata can name other contexts' schemas; its function calls remain checked.
Test-support modules have separate, unchecked boundaries so fixtures can access
persistence directly. Production modules have no unchecked boundaries.

Use `mix compile --warnings-as-errors` and `mix credo --strict` to enforce these
rules; both run in `./scripts/check`. Register new context boundaries, their
exports and dependencies, and the ownership check's context list when adding a
context. Architecture regression tests live in `test/architecture` and `test/credo`.

The shared translation backend is `HamsterTravel.Utilities.Gettext`. Domain code
uses the `:public_url` application setting for absolute links; production derives
it from the same `PHX_SCHEME`, `PHX_HOST`, and `PHX_PORT` values as the endpoint.

## Deployment

Production is deployed locally with Docker Compose and the Go deployment tool.
Production runbooks are stored with the machine-local infrastructure.

Common production operations are available through Mix:

```bash
mix deploy.status
mix deploy.run
mix db.prod.backup
```

## JavaScript dependencies

Install the locked npm dependency tree or update dependencies allowed by
`assets/package.json`:

```bash
mix assets.npm.install
mix assets.npm.update
```

`mix assets.build` and `mix assets.deploy` run `mix assets.npm.install`
automatically before compiling assets.

Keep the Tailwind version in `config/config.exs` aligned with the pinned
`tailwindcss` and `@tailwindcss/cli` packages in `assets/package.json`. Run
`mix assets.npm.install` after updating those packages. When the esbuild version
changes in `config/config.exs`, run `mix esbuild.install` to refresh its executable.

## Styles

Tailwind CSS 4 runs through the npm CLI installed with the asset dependencies.
The `tailwind` Mix dependency invokes that CLI using the existing asset build
commands. The CLI, core package, and forms plugin are pinned in `assets/package.json`
and `assets/package-lock.json`. Petal Components 4 supplies the shared component
styles and LiveView hooks. Alpine.js remains in use for the app's own interactions.

`assets/css/app.css` declares source paths, plugins, and the class-based dark
variant. Keep application colors in `assets/css/colors.css` and Heroicons in
`assets/vendor/heroicons.js`. When adding a dependency that renders utility
classes, add its template directory with `@source` in `app.css`.

Build with `mix assets.build`, or use `mix assets.deploy` to verify minification
and asset digests. The [Chromium tests](test/e2e/README.md) cover responsive
navigation, dark mode, form styling, and icon sizing.

## MCP and ChatGPT

The [MCP v1 specification](docs/mcp.md) documents the authenticated `/mcp` endpoint,
six batched travel-planning tools, OAuth linking, and shared planning instructions sent during initialization.
Export the exact tool schemas with `mix mcp.spec --output docs/mcp-tools.json`.
Connect the hosted endpoint directly as a custom MCP plugin in ChatGPT; no separate plugin package is needed.
