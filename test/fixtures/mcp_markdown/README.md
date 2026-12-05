# Real-note Markdown regressions

These are complete note bodies read from `hamster_travel_dev` on 2026-12-04. The database was not
modified. `sources.json` records the source IDs and titles; fixtures contain travel text and public
links, without user/account IDs or credentials. Tests use these files and never connect to dev DB.

| Fixture | Source feature |
| --- | --- |
| todo | Eight real checked Tiptap tasks, two adjacent lists, public links and escaped URL queries |
| bullets | Bold dish names, three bullet lists, trailing spaces inside bold text, hard breaks and a rule |
| numbered | Ten numbered items with multiple paragraphs, italic text beside punctuation, bold and links |
| bold | Long Russian prose with inline bold phrases and paragraph boundaries |
| literal_numbers | Numbered text written with line breaks rather than actual list nodes |
| legacy_breaks | Long travel report with legacy paragraphs, consecutive breaks and punctuation |

Each `.html` is the original source. `.md` is the reviewed Markdown expectation, and `.rendered.html`
is the expected editor-compatible HTML produced from that Markdown. Unit tests check each direction
independently, then check round-trip stability plus visible text, ordered link targets/labels,
emphasis and checkbox states. They do not require formatting class names or empty paragraph nodes
to survive a full format conversion. Separate edit tests assert exact preservation of untouched HTML.

The private, read-only corpus check also ran both converters over all **291 nonempty dev notes**:
291 retained their visible text (ignoring whitespace), link targets/labels, emphasis and checkbox
states, and all 291 produced stable Markdown after HTML→Markdown→HTML→Markdown. Selected fixtures retain the real cases that exposed literal numbering,
hard-break whitespace, adjacent checklist groups, and emphasis next to non-space punctuation.

Run the converter and MCP boundary regressions with:

```bash
mix test test/hamster_travel/mcp/markdown_test.exs test/hamster_travel/mcp/markdown_boundary_test.exs
```

Repeat the read-only whole-database check without starting another web server:

```bash
mix run --no-start scripts/mcp_evals/audit_markdown.exs
```

The audit refuses other databases, reports aggregate preservation counts and failing note IDs,
and checks that the original note bodies remain unchanged. It does not write or export note bodies.
