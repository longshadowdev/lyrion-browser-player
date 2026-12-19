// Browser Player for Lyrion Music Server.
//
// Loaded into the Material skin's page through Material's custom.js (see
// MaterialHook.pm). Registers this browser as a Lyrion player through the
// plugin's /browserplayer/api endpoint, long-polls it for commands (play,
// pause, volume...), plays the stream LMS serves at /stream.mp3 in an
// <audio> element, and reports playback events back.
(() => {
	'use strict';

	if (window.lyrionBrowserPlayer) return;     // loaded twice

	const API = '/browserplayer/api';
	const POLL_TIMEOUT = 35000;     // the server holds polls for 20s
	const STATE_EVERY = 5000;       // progress reports while playing

	const audio = document.createElement('audio');
	audio.id = 'lyrion-browser-player-audio';
	audio.preload = 'auto';
	audio.style.display = 'none';
	document.body.appendChild(audio);

	// Shown only when the browser refuses to start audio without a click.
	const overlay = document.createElement('div');
	overlay.style.cssText = 'position:fixed;inset:0;z-index:100000;display:none;align-items:center;' +
		'justify-content:center;background:rgba(0,0,0,.6);cursor:pointer';
	const enable = document.createElement('button');
	enable.type = 'button';
	enable.textContent = 'Click to play music in this browser';
	enable.style.cssText = 'font:18px system-ui,sans-serif;padding:14px 24px;border:0;border-radius:8px;' +
		'background:#2196f3;color:#fff;cursor:pointer';
	overlay.appendChild(enable);
	document.body.appendChild(overlay);
	const showOverlay = show => { overlay.style.display = show ? 'flex' : 'none'; };

	const id = playerId();
	const tab = Math.random().toString(36).slice(2) + Date.now().toString(36);
	let name = defaultName();

	// For debugging (and tests): which player this browser is.
	window.lyrionBrowserPlayer = { id, get name() { return name; } };

	let alive = true;
	let seq = 0;                    // id of the stream the server last sent
	let stopped = true;
	let started = false;            // 'playing' seen for the current stream
	let waitingUnpause = false;     // autostart off: wait for 'unpause'
	let bufferedSent = false;
	let pauseTimer = null;
	let lastState = 0;
	let ignorePauseUntil = 0;
	let unlocked = false;
	let blocked = false;            // play() was refused by autoplay rules

	// --- identity ---------------------------------------------------------

	function playerId() {
		const key = 'browserplayer.id';
		let value = null;
		try { value = localStorage.getItem(key); } catch (e) { /* private mode */ }
		if (!/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/.test(value || '')) {
			// 02:... is a "locally administered" MAC, so it can't clash with real hardware.
			const bytes = crypto.getRandomValues(new Uint8Array(5));
			value = ['02', ...Array.from(bytes, b => b.toString(16).padStart(2, '0'))].join(':');
			try { localStorage.setItem(key, value); } catch (e) { /* private mode */ }
		}
		return value;
	}

	function defaultName() {
		const ua = navigator.userAgent;
		const browser =
			/Edg\//.test(ua) ? 'Edge' :
			/OPR\//.test(ua) ? 'Opera' :
			/Firefox\//.test(ua) ? 'Firefox' :
			/Chrome\//.test(ua) ? 'Chrome' :
			/Safari\//.test(ua) ? 'Safari' : 'Browser';
		const os =
			/iPhone/.test(ua) ? 'iPhone' :
			/iPad/.test(ua) ? 'iPad' :
			/Android/.test(ua) ? 'Android' :
			/CrOS/.test(ua) ? 'ChromeOS' :
			/Mac OS X/.test(ua) ? 'Mac' :
			/Windows/.test(ua) ? 'Windows' :
			/Linux/.test(ua) ? 'Linux' : '';
		return os ? `${browser} on ${os}` : browser;
	}

	// --- status --------------------------------------------------------------

	// No UI of its own inside Material: the state goes on <html data-browser-player>
	// (handy for debugging and tests) and changes are logged to the console.
	function setStatus(state, text) {
		if (document.documentElement.dataset.browserPlayer === state) return;
		document.documentElement.dataset.browserPlayer = state;
		console.info(`Browser Player: ${text || state} (${name}, ${id})`);
	}

	function showStatus() {
		if (!alive) return;
		setStatus(started && !audio.paused && !stopped ? 'playing' : 'connected');
	}

	// --- server communication ---------------------------------------------

	async function api(op, extra, timeout) {
		const ctl = new AbortController();
		const timer = setTimeout(() => ctl.abort(), timeout || 10000);
		try {
			const res = await fetch(API, {
				method: 'POST',
				headers: { 'Content-Type': 'application/json' },
				body: JSON.stringify({ id, tab, op, ...extra }),
				cache: 'no-store',
				signal: ctl.signal,
			});
			if (!res.ok) throw new Error(`HTTP ${res.status}`);
			return await res.json();
		} finally {
			clearTimeout(timer);
		}
	}

	function report(event, extra) {
		lastState = Date.now();
		api('event', {
			event,
			seq,
			elapsed: audio.currentTime || 0,
			playing: !stopped && !audio.paused && !audio.ended && audio.readyState > 2,
			...extra,
		}).catch(() => {});
	}

	// Send a command to LMS on behalf of this player (used for media keys and
	// pauses that the browser or OS started, e.g. headphones unplugged).
	function rpc(cmd) {
		fetch('/jsonrpc.js', {
			method: 'POST',
			headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ id: 1, method: 'slim.request', params: [id, cmd] }),
		}).catch(() => {});
	}

	const sleep = ms => new Promise(r => setTimeout(r, ms));

	async function run() {
		let delay = 1000;
		while (alive) {
			try {
				const hello = await api('hello', { name });
				if (!hello.ok) throw new Error('server could not add the player');
				delay = 1000;
				showStatus();
				if (wantSelect) selectInMaterial();

				let reset = false;
				while (alive && !reset) {
					const res = await api('poll', {}, POLL_TIMEOUT);
					for (const cmd of res.cmds || []) {
						if (cmd.cmd === 'reset') reset = true;
						else handle(cmd);
					}
				}
			} catch (e) {
				if (!alive) return;
				setStatus('error', 'can’t reach the Lyrion server, retrying');
				await sleep(delay);
				delay = Math.min(delay * 2, 15000);
			}
		}
	}

	// --- commands from the server -----------------------------------------

	function handle(cmd) {
		switch (cmd.cmd) {
		case 'play':
			clearTimeout(pauseTimer);
			seq = cmd.seq;
			stopped = false;
			started = false;
			bufferedSent = false;
			waitingUnpause = !cmd.autostart;
			ignorePauseUntil = Date.now() + 1000;
			audio.src = cmd.url + (cmd.url.includes('?') ? '&' : '?') + 'bp=' + seq + '-' + Date.now();
			audio.load();
			if (cmd.autostart) tryPlay();
			break;
		case 'pause':
			clearTimeout(pauseTimer);
			ignorePauseUntil = Date.now() + 1000;
			audio.pause();
			break;
		case 'pauseFor':
			ignorePauseUntil = Date.now() + 1000;
			audio.pause();
			clearTimeout(pauseTimer);
			pauseTimer = setTimeout(tryPlay, cmd.ms);
			break;
		case 'unpause':
			clearTimeout(pauseTimer);
			waitingUnpause = false;
			if (!stopped && audio.getAttribute('src')) tryPlay();
			break;
		case 'stop':
			stopAudio();
			break;
		case 'volume':
			audio.volume = Math.max(0, Math.min(1, Number(cmd.gain) || 0));
			break;
		case 'name':
			if (cmd.name) name = cmd.name;
			break;
		case 'replaced':
			alive = false;
			stopAudio();
			setStatus('replaced', 'this player is now open in another tab');
			break;
		}
		showStatus();
	}

	function stopAudio() {
		clearTimeout(pauseTimer);
		stopped = true;
		started = false;
		ignorePauseUntil = Date.now() + 1000;
		audio.pause();
		audio.removeAttribute('src');
		audio.load();
	}

	function tryPlay() {
		audio.play().then(() => {
			blocked = false;
			showOverlay(false);
		}).catch(err => {
			// Autoplay blocked: the user has to interact with the page first.
			if (err && err.name === 'NotAllowedError') {
				blocked = true;
				showOverlay(true);
			}
		});
	}

	// --- audio element events ---------------------------------------------

	audio.addEventListener('playing', () => {
		if (stopped) return;
		showOverlay(false);
		if (!started) {
			started = true;
			report('started');
		} else {
			report('state');
		}
		showStatus();
	});

	audio.addEventListener('pause', () => {
		if (stopped || audio.ended) return;
		if (started && Date.now() > ignorePauseUntil) {
			// Not asked for by LMS: the browser or OS paused us. Tell LMS.
			rpc(['pause', '1']);
		}
		report('state');
		showStatus();
	});

	audio.addEventListener('waiting', () => { if (!stopped && started) report('state'); });

	audio.addEventListener('canplay', () => {
		if (stopped || !waitingUnpause || bufferedSent) return;
		bufferedSent = true;
		report('buffered');
	});

	audio.addEventListener('timeupdate', () => {
		if (!stopped && started && Date.now() - lastState > STATE_EVERY) report('state');
	});

	audio.addEventListener('ended', () => {
		if (stopped) return;
		report('ended');
		showStatus();
	});

	audio.addEventListener('error', () => {
		if (stopped || !audio.getAttribute('src')) return;
		report('error', { code: audio.error ? audio.error.code : 0 });
	});

	// --- autoplay unlock --------------------------------------------------

	// A short silent WAV, played on the first click so later play() calls
	// (which come from the server, not a click) are allowed.
	function silentWav() {
		const samples = 800;
		const buf = new ArrayBuffer(44 + samples);
		const v = new DataView(buf);
		const str = (o, s) => [...s].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0)));
		str(0, 'RIFF'); v.setUint32(4, 36 + samples, true); str(8, 'WAVE');
		str(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
		v.setUint32(24, 8000, true); v.setUint32(28, 8000, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true);
		str(36, 'data'); v.setUint32(40, samples, true);
		for (let i = 0; i < samples; i++) v.setUint8(44 + i, 128);
		return URL.createObjectURL(new Blob([buf], { type: 'audio/wav' }));
	}

	function unlock() {
		if (blocked && !stopped) {
			tryPlay();
		} else if (!unlocked && stopped && !audio.getAttribute('src')) {
			audio.src = silentWav();
			audio.play().catch(() => {});
		}
		unlocked = true;
	}

	for (const type of ['pointerdown', 'keydown', 'touchend']) {
		document.addEventListener(type, unlock, true);
	}

	enable.addEventListener('click', () => {
		showOverlay(false);
		unlock();
	});

	// --- selecting this player in Material ------------------------------------

	// /browserplayer redirects to /material/?browserplayer: select this browser
	// as Material's current player once Material lists it.
	const wantSelect = new URLSearchParams(location.search).has('browserplayer');
	let selectTimer = null;

	function selectInMaterial() {
		if (selectTimer) return;
		const until = Date.now() + 30000;
		selectTimer = setInterval(() => {
			const bus = window.bus;
			const players = bus && bus.$store && bus.$store.state && bus.$store.state.players;
			const current = bus && bus.$store && bus.$store.state.player;
			if (players && players.some(p => p.id === id)) {
				if (!current || current.id !== id) bus.$emit('setPlayer', id);
				clearInterval(selectTimer);
			} else if (Date.now() > until) {
				clearInterval(selectTimer);
			}
		}, 500);
	}

	window.addEventListener('pagehide', () => {
		const body = JSON.stringify({ id, tab, op: 'bye' });
		navigator.sendBeacon && navigator.sendBeacon(API, new Blob([body], { type: 'text/plain' }));
	});

	run();
})();
