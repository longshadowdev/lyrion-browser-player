#!/usr/bin/env node
// End-to-end test: open Material in headless Chromium, check the browser
// appears as an LMS player, then drive playback through JSON-RPC and check the
// page's <audio> element follows.
//
//   LMS_HTTP=9100 node t/browser-test.js
//
// Needs a running dev server with t/music scanned and Material installed (t/smoke.sh
// uses the stand-in in t/fake-material), and Playwright (require('playwright'))
// with Chromium. Run by t/smoke.sh when available.
'use strict';

const { chromium } = require('playwright');

const base = `http://localhost:${process.env.LMS_HTTP || 9000}`;
let failed = 0;

function check(cond, desc) {
	console.log(`${cond ? 'ok  ' : 'FAIL'} ${desc}`);
	if (!cond) failed++;
}

async function rpc(player, cmd) {
	const res = await fetch(`${base}/jsonrpc.js`, {
		method: 'POST',
		body: JSON.stringify({ id: 1, method: 'slim.request', params: [player, cmd] }),
	});
	return (await res.json()).result;
}

async function waitFor(fn, desc, timeout = 10000) {
	const end = Date.now() + timeout;
	let value;
	while (Date.now() < end) {
		value = await fn();
		if (value) return value;
		await new Promise(r => setTimeout(r, 200));
	}
	check(false, `timed out waiting for: ${desc}`);
	return value;
}

(async () => {
	// Without a sound card Chromium "plays" audio instantly; --disable-audio-output
	// gives it a fake output that runs in real time.
	const browser = await chromium.launch({
		args: ['--autoplay-policy=no-user-gesture-required', '--disable-audio-output'],
	});
	const page = await browser.newPage();
	page.on('pageerror', e => check(false, `page error: ${e.message}`));

	try {
		// /browserplayer is a shortcut to Material that also selects this browser.
		await page.goto(`${base}/browserplayer`);
		check(page.url().endsWith('/material/?browserplayer'), `/browserplayer opens Material (${page.url()})`);
		const mac = await waitFor(() => page.evaluate(() => window.lyrionBrowserPlayer && window.lyrionBrowserPlayer.id), 'player script to load in Material');
		check(/^02(:[0-9a-f]{2}){5}$/.test(mac || ''), `player script loaded in Material, player id ${mac}`);

		const player = await waitFor(async () => {
			const r = await rpc('', ['players', 0, 50]);
			return (r.players_loop || []).find(p => p.playerid === mac);
		}, 'player to appear');
		check(player, `player listed as "${player && player.name}" (model ${player && player.model})`);
		const named = await waitFor(async () => {
			const r = await rpc('', ['players', 0, 50]);
			const p = (r.players_loop || []).find(x => x.playerid === mac);
			return p && /Chrome on /.test(p.name) && p.name;
		}, 'player to take the browser-suggested name');
		check(named, `player takes the browser-suggested name (${named})`);

		const selected = await waitFor(() => page.evaluate(id => window.bus.selected.includes(id), mac), 'Material to select the player');
		check(selected, 'Material selects the player when opened via /browserplayer');

		// Plain /material/ in another browser: also a player, but not selected.
		const other = await (await browser.newContext()).newPage();
		await other.goto(`${base}/material/`);
		const otherId = await waitFor(() => other.evaluate(() => window.lyrionBrowserPlayer && window.lyrionBrowserPlayer.id), 'player script in a second browser');
		const otherListed = await waitFor(async () => {
			const r = await rpc('', ['players', 0, 50]);
			return (r.players_loop || []).some(p => p.playerid === otherId);
		}, 'second browser to appear');
		check(otherId && otherId !== mac && otherListed, `a second browser on /material/ is another player (${otherId})`);
		await new Promise(r => setTimeout(r, 1500));
		check((await other.evaluate(() => window.bus.selected.length)) === 0, 'plain /material/ does not change the selected player');
		await other.close();

		const audio = () => page.$eval('#lyrion-browser-player-audio', a => ({
			src: a.getAttribute('src') || '', time: a.currentTime, paused: a.paused, volume: a.volume,
		}));
		const status = async () => rpc(mac, ['status', '-', 1, 'tags:a']);

		await rpc(mac, ['mixer', 'volume', 100]);
		const albums = await rpc('', ['albums', 0, 1, 'search:Test Tones']);
		await rpc(mac, ['playlistcontrol', 'cmd:load', `album_id:${albums.albums_loop[0].id}`]);

		await waitFor(async () => (await audio()).time > 0.5, 'audio to play');
		let a = await audio();
		check(a.src.startsWith('/stream.mp3?player='), `audio plays the LMS stream (${a.src})`);
		let s = await status();
		check(s.mode === 'play', `LMS mode is play (${s.mode})`);
		// Like squeezelite, the player reports its position once a second.
		const elapsed = await waitFor(async () => (await status()).time > 0 && (await status()).time, 'LMS elapsed time');
		check(elapsed > 0, `LMS reports elapsed time (${elapsed})`);

		await rpc(mac, ['pause', '1']);
		await waitFor(async () => (await audio()).paused, 'audio to pause');
		const pausedAt = (await audio()).time;
		await new Promise(r => setTimeout(r, 700));
		check((await audio()).time === pausedAt, 'audio stays paused');
		check((await status()).mode === 'pause', 'LMS mode is pause');

		await rpc(mac, ['pause', '0']);
		await waitFor(async () => { const x = await audio(); return !x.paused && x.time > pausedAt; }, 'audio to resume');
		check((await status()).mode === 'play', 'LMS mode is play after resume');

		await rpc(mac, ['mixer', 'volume', 50]);
		await waitFor(async () => (await audio()).volume < 0.5, 'volume to drop');
		a = await audio();
		check(a.volume > 0 && a.volume < 0.5, `volume 50 maps to gain ${a.volume.toFixed(3)}`);

		// Track 1 is 4 seconds long: LMS should move on to track 2 by itself.
		await waitFor(async () => Number((await status()).playlist_cur_index) === 1, 'second track', 10000);
		s = await status();
		check(Number(s.playlist_cur_index) === 1 && s.mode === 'play', `moved to track 2 (${s.playlist_loop && s.playlist_loop[0].title})`);

		// Then the playlist ends.
		await waitFor(async () => (await status()).mode === 'stop', 'playlist to end', 10000);
		check((await status()).mode === 'stop', 'LMS stops at the end of the playlist');

		// Seeking restarts the stream part-way through. For FLAC that needs a
		// header the browser can decode (see plugin/custom-convert.conf).
		await rpc(mac, ['playlistcontrol', 'cmd:load', `album_id:${albums.albums_loop[0].id}`]);
		await waitFor(async () => (await audio()).time > 0.2, 'audio to play again');
		await rpc(mac, ['time', 2]);
		await waitFor(async () => { const x = await audio(); return x.time > 0.3 && x.time < 1.5; }, 'seeked stream to play');
		s = await status();
		check(Number(s.playlist_cur_index) === 0 && s.time >= 2, `seek plays the rest of track 1 (LMS time ${s.time.toFixed(1)})`);
		await rpc(mac, ['stop']);

		// Rename in LMS: the page picks up the new name.
		await rpc(mac, ['name', 'Kitchen Laptop']);
		const renamed = await waitFor(() => page.evaluate(() => window.lyrionBrowserPlayer.name === 'Kitchen Laptop'), 'rename to reach the page');
		check(renamed, 'page picks up the new player name');

		// Leaving the page disconnects the player.
		await page.goto('about:blank');
		const gone = await waitFor(async () => {
			const r = await rpc('', ['players', 0, 50]);
			const p = (r.players_loop || []).find(x => x.playerid === mac);
			return !p || !p.connected;
		}, 'player to disconnect after leaving the page');
		check(gone, 'player disconnected after leaving the page');
	} catch (e) {
		check(false, `exception: ${e.stack || e}`);
	} finally {
		await browser.close();
	}

	console.log(failed ? `BROWSER TEST FAILED (${failed})` : 'BROWSER TEST PASSED');
	process.exit(failed ? 1 : 0);
})();
