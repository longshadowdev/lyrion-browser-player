# AGENTS.md

## This plugin: Browser Player

Makes every browser with the Material skin open a Lyrion player. See README.md for the
user view. The default skin is deliberately not supported.

| File | Role |
| --- | --- |
| `plugin/Bridge.pm` | One SlimProto client connection (to our own port 3483) per browser; turns `strm`/`audg`/`setd` frames into JSON commands, browser events into `STAT` frames. Serves `/browserplayer/api` (long-poll JSON) and the `/browserplayer` shortcut (redirect to `/material/?browserplayer`) as raw HTTP functions |
| `plugin/MaterialHook.pm` | Adds player.js to Material (`postinitPlugin`): `registerPluginJS` on Material 6.5.1+, else a marked block in `<prefs>/material-skin/custom.js` (removed again once the API exists). `merge()` is pure and keeps the user's own content |
| `plugin/Player.pm` | Player class (a `Slim::Player::SqueezePlay`), registered for HELO device id 113 with `Slimproto->addPlayerClass`. `canDirectStream` is 0 so LMS always proxies streams |
| `plugin/HTML/EN/plugins/BrowserPlayer/player.js` | Runs inside Material's page: player id in localStorage, long poll, hidden `<audio id="lyrion-browser-player-audio">`, event reports, autoplay unlock and overlay. With `?browserplayer` in the URL it selects itself via Material's `bus.$emit('setPlayer', id)` once Material lists it. State on `<html data-browser-player>`, id/name on `window.lyrionBrowserPlayer` |
| `plugin/Settings.pm` | Settings page: link to the player page, connected browsers |
| `plugin/custom-convert.conf` | `flc flc browserplayer *`: re-encode FLAC for this model, so seeks start with a FLAC header (LMS loads `custom-convert.conf` from plugin roots) |
| `t/browser-test.js` | End-to-end Playwright test through the Material page (register, select, play, pause, volume, seek, next track, end, rename, leave). Run by `t/smoke.sh` when `require('playwright')` works; set `NODE_PATH` if it isn't global |
| `t/fake-material/` | Test-only stand-in for the Material plugin: a `material` skin, `registerPluginJS`/`getPluginJS`, `material/custom.js`, a minimal `bus`/player store. `FAKE_MATERIAL_MODE=old` drops `registerPluginJS`. `t/smoke.sh` runs everything in both modes |
| `t/music/` | Two 4-second FLAC tones |

Protocol notes (how the bridge behaves like squeezelite):
- `strm s` → JSON `play` with the `/stream.mp3?player=<mac>` path, and `STMc` at once.
  Browser `playing` → `STMs`. Browser `ended` → `STMd` (LMS then sends the next `strm s`);
  if no new stream comes within 1.5 s → `STMu` (playlist over).
- Every STAT event is ignored by LMS until an `STMc` has been sent for the player.
- Send `STMt` about once a second while a stream is active: LMS's elapsed time comes only
  from STAT frames.
- Volume: `audg` carries a 16.16 linear gain, which maps directly onto `audio.volume`.
- Name: LMS asks with `setd` id 0. Reply with the browser's suggested name if LMS only has
  its placeholder (the model name, maybe with a number), else reply empty so LMS sends its
  stored name. Echo a `setd` with a value back as `SETD`, like squeezelite.
- Each browser event carries the stream `seq`. Events for an older stream are ignored.
- A browser that hasn't polled for 45 s is dropped (socket closed → LMS disconnects the player).

Gotchas found here:
- Material's `registerPluginJS($path)` is a plain function (`my $js = shift`). Calling it as
  `Plugins::MaterialSkin::Plugin->registerPluginJS(...)` registers the class name, which
  Material rejects. The path must start with `plugins/`; Material prints it as a relative
  `<script src>`, so it's fetched as `/material/plugins/...`, which LMS resolves through
  the plugin's `HTML/EN` folder.
- Call Material's API from `postinitPlugin`: plugin init order isn't guaranteed.
- Material's `setPlayer` ignores ids it hasn't listed yet. Wait for the id to appear in
  `bus.$store.state.players`.
- When seeking a FLAC file that's passed through (`flc flc * *` = `-`), LMS streams from a
  frame boundary with no FLAC header (FLAC has no `getInitialAudioBlock`). Browsers reject
  that (`MEDIA_ERR_SRC_NOT_SUPPORTED`), hence `custom-convert.conf`. MP3 seeks are fine.
- `.html` files under `HTML/EN/plugins/<Name>/` are not served unless registered with
  `Slim::Web::Pages->addPageFunction`. `.js` and `.css` files are served as static files.
- Raw HTTP functions (`Slim::Web::Pages->addRawFunction`) can answer later: keep
  `$httpClient`/`$response` and call `Slim::Web::HTTP::addHTTPResponse` when ready. That's how
  the long poll works. Check `$httpClient->connected` first.
- Headless Chromium without a sound card plays audio instantly (a 4 s track "ends" at once).
  Launch it with `--disable-audio-output` to get a real-time clock. Headless Chromium also
  ignores `--autoplay-policy`, so to test blocked autoplay, stub `HTMLMediaElement.play`.

---

Guide for AI coding agents (and humans) working on this Lyrion Music Server (LMS) plugin.
`CLAUDE.md` and `.github/copilot-instructions.md` point here. Keep this file up to date when
you learn something non-obvious about LMS.

## What this is

A third-party plugin for [Lyrion Music Server](https://lyrion.org) (formerly Logitech Media
Server / Squeezebox Server), written in Perl. LMS loads it from
`<cachedir>/InstalledPlugins/Plugins/<Name>/` as the package namespace `Plugins::<Name>::*`.
LMS source: <https://github.com/LMS-Community/slimserver>. Read it; it is the only complete API
reference. `scripts/lms-checkout.sh` clones it to `.lms/slimserver` (gitignored).

## Layout

```
plugin/                 Everything that ships in the release zip (zip root = this dir)
  install.xml           Manifest: id (UUID), module, importmodule, version, minVersion, optionsURL
  Plugin.pm             Plugins::<Name>::Plugin. Server-process entry point (initPlugin)
  Importer.pm           Plugins::<Name>::Importer. Scanner-process entry point (optional)
  Settings.pm           Web settings page handler (Slim::Web::Settings subclass)
  strings.txt           Translations. TAB-indented. See "Strings"
  HTML/EN/plugins/<Name>/settings/basic.html   Template Toolkit settings page
repo.xml                Repository file users add to LMS; updated by the release workflow
scripts/                Dev tooling (not shipped)
t/smoke.sh              Optional plugin-specific checks run by scripts/smoke-test.sh
t/music/                Optional test library (tiny tagged audio files) for the smoke test
docs/lms-api-cheatsheet.md   Where to find things in the LMS source
```

## Commands

| What | Command |
| --- | --- |
| First-time setup of a new plugin from the template | `scripts/init.sh MyPlugin --author "Name" --repo owner/repo --desc "..."` |
| Static checks (`perl -c` against LMS libs, XML, strings) | `scripts/check.sh` |
| Boot LMS with the plugin and `t/music`, scan, run `t/smoke.sh` | `scripts/smoke-test.sh` |
| Run LMS from source with the plugin (foreground) | `scripts/dev-server.sh` |
| Same in background / stop / status | `scripts/dev-server.sh start` / `stop` / `status` |
| Send a CLI command to the dev server | `scripts/lms.sh albums 0 10 tags:la` |
| Release | GitHub Actions, "Release" workflow, enter a version |

Run `scripts/check.sh` after every change and `scripts/smoke-test.sh` before you finish.
Both need only `perl`, `git` and `curl`: LMS bundles its CPAN modules, so there is nothing to
install. The dev server stores state in `.lms/state` (logs in `.lms/state/logs/`), music in
`.lms/music`, and listens on port 9000 (`LMS_HTTP` to change). If LMS is already running on
the machine, set `LMS_HTTP=9100 LMS_CLI=9190`. When running as root it switches to the
`nobody` user, because LMS refuses to run as root.

**Verifying behaviour:** use `scripts/lms.sh` (JSON-RPC) rather than the web UI. Most UI menus
can be reached as CLI queries. For example, an album's context menu is
`scripts/lms.sh albuminfo items 0 50 album_id:<id>`, and following an item uses the
`item_id:` the previous result returned. The CLI reference is served by the dev server at
`/html/docs/cli-api.html`.

## Two processes: server and scanner

- **Server** (`slimserver.pl`) loads `<module>` (`Plugin.pm`) and calls `initPlugin` and,
  later, `postinitPlugin`. It has players, the web UI, the CLI and an event loop.
- **Scanner** (`scanner.pl`) is a separate process launched for library scans. It loads
  `<importmodule>` (`Importer.pm`) **only**, and calls its `initPlugin`. `main::SCANNER` is true there.
  There are no players, no web UI and no timers. Prefs are shared through the YAML pref files.
- Code shared by both goes in a separate module (e.g. `Plugins::<Name>::Common`) that does not
  `use` server-only modules (`Slim::Web::*`, `Slim::Player::*`, `Slim::Buttons::*`).
- Post-scan hook: `Slim::Music::Import->addImporter($class, { type => 'post', weight => N,
  onlineLibraryOnly => 1, use => 1 })`. Then `startScan` runs after every scan. It must call
  `Slim::Music::Import->endImporter($class)`. Weight orders importers: VirtualLibraries
  is 100 and OnlineLibrary's genre mapping is 100. `onlineLibraryOnly => 1` means it also runs on
  scans that only refresh online libraries (Spotty, Qobuz, Tidal "add to library").

## Conventions

- Tabs for indentation in Perl, XML, HTML and strings.txt. `use strict;` in every module, and end modules with `1;`.
- Logging: `my $log = Slim::Utils::Log->addLogCategory({ category => 'plugin.<lcname>', ... })`
  once, in Plugin.pm. Other modules use `logger('plugin.<lcname>')`. Guard every debug or info call:
  `main::INFOLOG && $log->is_info && $log->info(...)` (and `main::DEBUGLOG && $log->is_debug`).
  These constants are compiled out in production builds. Turn debug on with
  `LMS_ARGS="--debug plugin.<lcname>=debug" scripts/dev-server.sh`.
- Prefs: `my $prefs = preferences('plugin.<lcname>'); $prefs->init({ key => default });`.
  They're stored in `<prefsdir>/plugin/<lcname>.prefs`. Values can be refs (arrays and hashes). Call
  `$prefs->set(key => $value)` again after mutating a ref, otherwise the change won't be saved.
- Strings: every user-visible string is a token in `strings.txt`, and plugin tokens start with
  `PLUGIN_<UCNAME>_`. Use `cstring($client, 'TOKEN', @args)` in code and `[% "TOKEN" | string %]`
  in templates. `%s` placeholders are filled by sprintf.
- Never block the server: no `sleep`, no synchronous HTTP (`LWP` etc.) in server code. Use
  `Slim::Networking::SimpleAsyncHTTP` and `Slim::Utils::Timers`. Blocking is fine in the scanner.
- Database: `Slim::Schema->dbh` gives a DBI handle to the SQLite library DB, and
  `Slim::Schema->rs('Album')->find($id)` gives DBIx::Class objects. The schema is in `SQL/SQLite/schema_*_up.sql`.
  After writing directly, call `Slim::Schema->wipeCaches` in the server and
  `Slim::Schema->forceCommit` in the scanner.
- **Row IDs are not stable.** A "clear library and rescan" recreates every album, track and contributor
  with new IDs. Anything you persist must use stable keys: names, MusicBrainz IDs, `extid`
  (online sources, e.g. `spotify:album:…`), or file URLs.
- Compatibility: `install.xml` `minVersion` is the oldest LMS you support. Check that
  any API you use exists in that version (`git log -S` in the slimserver repo).

## Strings

```
PLUGIN_MYPLUGIN_HELLO
	EN	Hello %s
	DE	Hallo %s
```

The token goes on its own line, then one line per language: TAB, language code, TAB, text.
Spaces instead of tabs break loading silently, and `scripts/check.sh` catches that.

## Releasing

1. Merge to `main` with CI green.
2. Actions → **Release** → Run workflow → version (e.g. `1.2.0`).
3. The workflow bumps `plugin/install.xml`, builds `<Name>-<version>.zip`, updates
   `repo.xml` (version, url, sha1), commits, tags and creates a GitHub release.
4. Users add `https://raw.githubusercontent.com/<owner>/<repo>/main/repo.xml` under
   *Settings → Manage Plugins → Additional Repositories*. To be listed in the official
   repository, open a PR adding that URL to
   <https://github.com/LMS-Community/lms-plugin-repository>.

## Gotchas

- A plugin that fails to compile is disabled with an error in `server.log`, and the UI doesn't show
  it. Always check the log (`grep -i plugins::<name> .lms/state/logs/server.log`).
- Scans that run inside the server (auto-rescan on file changes, "Rescan Album",
  `rescan album <id>`) do **not** run post-scan importers. They only send `rescan done`. If
  your importer has to keep the library in some state, also subscribe to
  `[['rescan'], ['done']]` in `Plugin.pm` and keep the work idempotent.
- `$prefs->set` writes the file about 10 seconds later. The scanner is a separate process
  that reads the pref files, so call `$prefs->savenow` when a scan might start straight away
  and must see the change. Never write prefs from the scanner: the server would overwrite it.
- Info-menu item ids (`item_id:` in `albuminfo items`) are positions. They change when the
  menu's contents change, so look items up by name in tests.
- In Perl test helpers like `ok($cond, $desc)`, a failed `=~` in list context returns `()`
  and shifts `$desc` into `$cond`, which makes the check pass. Give the helper a `($$)`
  prototype or wrap conditions in `scalar(...)`.
- `initPlugin` in `Plugin.pm` should call `$class->SUPER::initPlugin(@_)` (Slim::Plugin::Base).
- Template files are cached by the server. Restart the dev server after editing HTML.
- `install.xml` `<id>` must stay the same forever: LMS uses it to track the installation.
- Album/Track/Artist info menus (`Slim::Menu::*Info->registerInfoProvider`) are what Material
  skin shows under "More". They're the easiest place to add actions to library items.
- LMS core maintainers have said they won't accept AI-generated PRs to LMS itself. This
  template is for third-party plugins, so say in your README if AI helped write yours.
