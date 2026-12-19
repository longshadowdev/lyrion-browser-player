# Lyrion plugin template

A GitHub template for [Lyrion Music Server](https://lyrion.org) plugins. It comes with a
working skeleton, a one-command local LMS, CI and a release workflow, and docs written so
that AI coding agents (Claude Code, Copilot, Cursor, Codex…) can work on a plugin without
guessing.

## What you get

- **Plugin skeleton** in `plugin/`: `install.xml`, `Plugin.pm` (album "More" menu example),
  `Settings.pm` + settings page, `Importer.pm` (optional post-scan hook in the scanner
  process), `strings.txt`.
- **`scripts/init.sh`**: renames the placeholders to your plugin name and generates the install id.
- **`scripts/dev-server.sh`**: runs LMS from source with your plugin symlinked in. Needs only
  `perl`, `git` and `curl`, because LMS bundles its own CPAN modules.
- **`scripts/check.sh`**: `perl -c` against the real LMS libraries, XML checks and
  `strings.txt` lint.
- **`scripts/smoke-test.sh`**: boots LMS, checks the plugin loaded, runs a scan and runs your
  `t/smoke.sh`.
- **`scripts/lms.sh`**: one-line JSON-RPC client for poking the dev server.
- **CI** (`.github/workflows/ci.yml`): checks and the smoke test on every PR.
- **Release** (`.github/workflows/release.yml`): builds the zip and updates `repo.xml`
  (version, url, sha1), then tags and publishes a GitHub release.
- **AI docs**: `AGENTS.md` (the canonical guide), `CLAUDE.md`, `.github/copilot-instructions.md`
  and `docs/lms-api-cheatsheet.md`.

## Start a plugin

1. Click **Use this template** on GitHub and clone your new repo.
2. Run:

   ```bash
   scripts/init.sh MyPlugin --desc "What it does"
   scripts/check.sh
   scripts/smoke-test.sh
   ```

3. Start a dev server and open http://localhost:9000:

   ```bash
   scripts/dev-server.sh
   ```

4. Edit `plugin/`, replace this README, and release from the Actions tab.

See [AGENTS.md](AGENTS.md) for how LMS plugins work and the conventions used here.

## License

GPL-2.0, the same as Lyrion Music Server.
