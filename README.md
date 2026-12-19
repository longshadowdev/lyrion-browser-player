# Browser Player for Lyrion Music Server

Use any web browser as a Lyrion player. Open the player page on a laptop, phone or
tablet, and that browser shows up in the player list of every Lyrion app (Material, the
default web UI, iPeng, Squeezer…) like any other player. Choose it, press play, and the
music comes out of that device.

No apps or extra software: audio streams from the server to the browser over normal HTTP.

## Use

1. Open `http://<your-server>:9000/browserplayer` in a browser. The plugin's settings page
   (*Settings → Manage Plugins → Browser Player → Settings*) has a link to it too.
2. The page shows the Lyrion web interface (Material if it's installed, otherwise the
   default skin) with this browser already selected as the player. It's named after the
   browser, e.g. **Chrome on Mac**. Rename it in the player's settings like any other player.
3. Play something. Keep the tab open while it plays. Closing it removes the player.

A dot at the top of the page shows the connection: green when connected, blue when
playing, red when the server can't be reached (the page keeps retrying). Hover over the
dot to see the player's name.

Some browsers (Safari especially) only allow audio after you've clicked something on the
page. If playback is blocked you'll see **Click to enable audio in this browser**. Click it
once and the music starts.

Pause, skip, seek, volume and the playlist work from any Lyrion app. Where the browser
supports it, the keyboard's media keys and the phone's lock-screen controls work too.

To use a different web interface in the page, add `?ui=` with its path, e.g.
`/browserplayer?ui=/` for the default skin.

## Install

Add this repository URL in *Settings → Manage Plugins → Additional Repositories*, then
install **Browser Player**:

```
https://raw.githubusercontent.com/longshadowdev/lyrion-browser-player/main/repo.xml
```

Requires LMS 8.3 or later.

## How it works

- For each open player page, the plugin opens an ordinary SlimProto connection to the
  server's own player port (3483), as a hardware Squeezebox or squeezelite would. LMS sees a
  real player, so every app can control it.
- The page long-polls the plugin (`/browserplayer/api`) for what LMS asked the player to do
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
- The page and the server must be reachable over plain HTTP on the same address and port,
  as the normal web UI is.

## Development

Built from [lyrion-plugin-template](https://github.com/longshadowdev/lyrion-plugin-template).
See [AGENTS.md](AGENTS.md). In short:

```bash
scripts/check.sh        # perl -c against LMS, XML, strings
scripts/smoke-test.sh   # boots LMS with t/music; plays it in headless Chromium if Playwright is installed
scripts/dev-server.sh   # LMS from source with the plugin, http://localhost:9000/browserplayer
```

Written with help from an AI coding assistant (Claude Code).

## License

GPL-2.0
