# Browser Player for Lyrion Music Server

Use any web browser as a Lyrion player. With the plugin installed, every browser that has
the [Material skin](https://github.com/CDrummond/lms-material) open shows up in the player
list of every Lyrion app (Material, iPeng, Squeezer…) like any other player. Choose it,
press play, and the music comes out of that device.

No apps or extra software: audio streams from the server to the browser over normal HTTP.

## Use

1. Install the plugin (below) and restart LMS. Material must be installed.
2. Open Material as usual. The browser appears in the player list, named after the browser,
   e.g. **Chrome on Mac**. Rename or hide it in the player settings like any other player.
3. Select it and play something. Keep the tab open while it plays: closing it removes the
   player.

`http://<your-server>:9000/browserplayer` opens Material with this browser already selected.

Some browsers (Safari especially) only allow audio after you've clicked something on the
page. Clicking anywhere in Material is enough. If playback was blocked anyway you'll see
**Click to play music in this browser**: click it once and the music starts.

Pause, skip, seek, volume and the playlist work from any Lyrion app.

The default skin isn't supported.

## Install

Add this repository URL in *Settings → Manage Plugins → Additional Repositories*, then
install **Browser Player**:

```
https://raw.githubusercontent.com/longshadowdev/lyrion-browser-player/main/repo.xml
```

Requires LMS 8.3 or later.

## How it works

- The plugin adds a script to Material's page (with Material's `registerPluginJS`, or on
  Material older than 6.5.1 a marked block in `material-skin/custom.js` in the LMS prefs
  folder; anything else in that file is left alone).
- For each browser running it, the plugin opens an ordinary SlimProto connection to the
  server's own player port (3483), as a hardware Squeezebox or squeezelite would. LMS sees a
  real player, so every app can control it.
- The script long-polls the plugin (`/browserplayer/api`) for what LMS asked the player to do
  (start a stream, pause, change volume…), and plays the stream from LMS's
  `/stream.mp3?player=…` in an `<audio>` element. It reports back when a track starts and
  ends, and how far it has played, which the plugin passes on as SlimProto status messages.
- The player declares FLAC and MP3 support. MP3 is sent as it is. Everything else (FLAC,
  AAC, ALAC, Ogg, WMA, DSD…) is converted to FLAC on the server with LMS's bundled tools,
  so every stream, including one started part-way through a track, begins with a header
  the browser can decode. You can see and change these rules in *Settings → Advanced →
  File Types*. Radio and streaming services are
  relayed through the server, never fetched by the browser itself.

## Limitations

- **Not synchronised.** The browser can join a sync group, but it won't stay in time with
  the other players.
- **Small gap between tracks.** The next track starts streaming when the current one has
  finished, so there's a short pause between tracks and no crossfade.
- **Keep the tab open.** Mobile browsers may stop audio in a background tab or when the
  screen locks, depending on the browser and OS.
- Every open Material tab is a player, including phones and tablets you only use as a
  remote. Hide the ones you don't want in the player settings. If a browser has Material
  open in several tabs, the most recently opened one is the player.

## Development

Built from [lyrion-plugin-template](https://github.com/longshadowdev/lyrion-plugin-template).
See [AGENTS.md](AGENTS.md). In short:

```bash
scripts/check.sh        # perl -c against LMS, XML, strings
scripts/smoke-test.sh   # boots LMS with t/music and a Material stand-in; plays it in headless Chromium if Playwright is installed
scripts/dev-server.sh   # LMS from source with the plugin
```

Written with help from an AI coding assistant (Claude Code).

## License

GPL-2.0
