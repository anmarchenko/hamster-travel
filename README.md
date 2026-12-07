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
Imported trips start with empty participant lists. The refresh skips trip covers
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

## Deployment

Production is deployed locally with Docker Compose and the Go deployment tool.
Production runbooks are stored with the machine-local infrastructure rather than
in this public repository.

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

When CLI versions change in `config/config.exs`, run `mix tailwind.install` and
`mix esbuild.install` to refresh the cached executables before building assets.

## Styles

Tailwind CSS 4 runs through the standalone CLI managed by the `tailwind` Mix
dependency. Its version is pinned in `config/config.exs`; no npm Tailwind package
is needed. Petal Components 4 supplies the shared component styles and LiveView
hooks. Alpine.js remains in use for the app's own interactions.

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
