package Plugins::BrowserPlayer::Bridge;

# Connects each open browser page to LMS as a player.
#
# For every browser (identified by a random MAC address it keeps in
# localStorage) we open a normal SlimProto connection to this server's own
# player port (3483) and act like a Squeezebox would: send HELO, answer
# heartbeats, and turn the server's strm/audg/setd frames into small JSON
# commands. The browser long-polls /browserplayer/api for those commands and
# plays the audio from /stream.mp3 with an <audio> element, posting back
# events (started, ended, paused...) that we report to LMS as STAT frames.
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License,
# version 2.

use strict;

use IO::Socket::INET;
use Socket qw(inet_ntoa);
use Time::HiRes;
use File::Basename qw(dirname);
use File::Spec::Functions qw(catfile);
use HTTP::Status qw(RC_OK RC_BAD_REQUEST RC_NOT_FOUND);
use JSON::XS::VersionOneAndTwo;

use Slim::Networking::Select;
use Slim::Utils::Log;
use Slim::Utils::Prefs;
use Slim::Utils::Timers;
use Slim::Utils::Unicode;

use constant DEVICE_ID     => 113;    # HELO device id we register for our player class
use constant DEVICE_NAME   => 'browserplayer';
use constant SLIMPROTO     => 3483;
use constant POLL_HOLD     => 20;     # seconds a long poll is held open
use constant SESSION_TTL   => 45;     # drop a browser that hasn't polled for this long
use constant UNDERRUN_WAIT => 1.5;    # seconds between "track ended" and "playlist ended"
use constant BUFFER_SIZE   => 2 * 1024 * 1024;
use constant OUTPUT_SIZE   => 3528000;
use constant CAPABILITIES  => 'Model=browserplayer,ModelName=Browser Player,MaxSampleRate=192000,flc,mp3';

my $log         = logger('plugin.browserplayer');
my $serverPrefs = preferences('server');

my %sessions;    # mac => session
my %bySocket;    # socket => session

sub init {
	Slim::Networking::Slimproto->addPlayerClass(DEVICE_ID, DEVICE_NAME, {
		client  => 'Plugins::BrowserPlayer::Player',
		display => 'Slim::Display::NoDisplay',
	});

	Slim::Web::Pages->addRawFunction(qr{^/browserplayer/api$}, \&handleApi);
	Slim::Web::Pages->addRawFunction(qr{^/browserplayer/?$}, \&handlePage);

	Slim::Utils::Timers::setTimer(undef, Time::HiRes::time() + 10, \&_reap);
	Slim::Utils::Timers::setTimer(undef, Time::HiRes::time() + 1, \&_tick);
}

sub shutdown {
	_endSession($_) for values %sessions;
}

sub sessions { values %sessions }

# The player page, at the short address /browserplayer. Its script is served
# as a static file from HTML/EN/plugins/BrowserPlayer/player.js.
my $pageFile = catfile(dirname(__FILE__), 'HTML', 'EN', 'plugins', 'BrowserPlayer', 'index.html');

sub handlePage {
	my ($httpClient, $response) = @_;

	my $body;
	if (open my $fh, '<:raw', $pageFile) {
		local $/;
		$body = <$fh>;
		close $fh;
	}

	if (!defined $body) {
		$log->error("Can't read $pageFile: $!");
		$body = 'Browser Player page not found';
		$response->code(RC_NOT_FOUND);
		$response->content_type('text/plain');
	}
	else {
		$response->code(RC_OK);
		$response->content_type('text/html; charset=utf-8');
	}

	$response->header('Cache-Control' => 'no-cache');
	$response->content_length(length $body);

	Slim::Web::HTTP::addHTTPResponse($httpClient, $response, \$body);
}

sub handleApi {
	my ($httpClient, $response) = @_;

	my $data = eval { from_json($response->request->content) };
	$data = {} unless ref $data eq 'HASH';

	my $id  = lc($data->{id} || '');
	my $tab = $data->{tab} || '';
	my $op  = $data->{op} || '';

	if ($id !~ /^(?:[0-9a-f]{2}:){5}[0-9a-f]{2}$/ || $tab !~ /^\w{1,64}$/ || !$op) {
		return _respond($httpClient, $response, { error => 'bad request' }, RC_BAD_REQUEST);
	}

	my $s = $sessions{$id};
	my $now = Time::HiRes::time();

	if ($op eq 'hello') {
		if ($s && $s->{tab} ne $tab) {
			# The same browser opened the player in another tab: that one wins.
			_queue($s, { cmd => 'replaced' });
			$s->{queue} = [];
		}

		$s ||= $sessions{$id} = { id => $id, queue => [] };
		$s->{tab}      = $tab;
		$s->{name}     = _cleanName($data->{name});
		$s->{lastSeen} = $now;

		_connect($s) unless $s->{sock};

		return _respond($httpClient, $response, { ok => $s->{sock} ? 1 : 0, id => $id });
	}

	if (!$s || $s->{tab} ne $tab) {
		return _respond($httpClient, $response, { cmds => [ { cmd => $s ? 'replaced' : 'reset' } ] });
	}

	$s->{lastSeen} = $now;

	if ($op eq 'poll') {
		_connect($s) unless $s->{sock};

		_flush($s, 1);    # a newer poll replaces any held one
		$s->{poll} = [ $httpClient, $response ];

		if (@{ $s->{queue} }) {
			_flush($s);
		}
		else {
			Slim::Utils::Timers::setTimer($s, $now + POLL_HOLD, \&_flush);
		}
		return;
	}

	if ($op eq 'event') {
		_event($s, $data);
		return _respond($httpClient, $response, { ok => 1 });
	}

	if ($op eq 'bye') {
		main::INFOLOG && $log->is_info && $log->info("$id: browser closed the player page");
		_endSession($s);
		return _respond($httpClient, $response, { ok => 1 });
	}

	_respond($httpClient, $response, { error => "unknown op $op" }, RC_BAD_REQUEST);
}

sub _respond {
	my ($httpClient, $response, $data, $code) = @_;

	return unless $httpClient && $httpClient->connected;

	my $body = to_json($data);

	$response->code($code || RC_OK);
	$response->content_type('application/json');
	$response->header('Cache-Control' => 'no-store');
	$response->content_length(length $body);

	Slim::Web::HTTP::addHTTPResponse($httpClient, $response, \$body);
}

sub _cleanName {
	my $name = shift;
	$name = '' unless defined $name && !ref $name;
	$name =~ s/[\x00-\x1f]//g;
	return substr($name, 0, 64);
}

# --- browser side ------------------------------------------------------------

sub _queue {
	my ($s, $cmd) = @_;

	main::DEBUGLOG && $log->is_debug && $log->debug("$s->{id} <- " . to_json($cmd));

	push @{ $s->{queue} }, $cmd;
	_flush($s);
}

# Answer the held long poll with whatever is queued. With $empty, answer it
# with nothing (used when a newer poll arrives).
sub _flush {
	my ($s, $empty) = @_;

	my $poll = delete $s->{poll} or return;
	Slim::Utils::Timers::killTimers($s, \&_flush);

	my $cmds = $empty ? [] : [ splice @{ $s->{queue} } ];
	_respond(@$poll, { cmds => $cmds });
}

sub _event {
	my ($s, $data) = @_;

	my $event = $data->{event} || '';

	main::DEBUGLOG && $log->is_debug && $log->debug("$s->{id} -> " . to_json($data));

	# Ignore late events about a stream that has since been replaced.
	return if defined $data->{seq} && $data->{seq} != ($s->{seq} || 0);

	if (defined $data->{elapsed}) {
		$s->{elapsed}   = $data->{elapsed} + 0;
		$s->{elapsedAt} = Time::HiRes::time();
	}
	$s->{playing} = $data->{playing} ? 1 : 0 if defined $data->{playing};

	return unless $s->{sock};

	if ($event eq 'started') {
		$s->{started} = 1;
		_stat($s, 'STMs');
	}
	elsif ($event eq 'buffered') {
		_stat($s, 'STMl');
	}
	elsif ($event eq 'ended' || ($event eq 'error' && $s->{started})) {
		_trackEnded($s);
	}
	elsif ($event eq 'error') {
		$s->{streaming} = 0;
		_stat($s, 'STMn');
	}
}

# The browser has played the whole track. Tell LMS the stream is done so it
# sends the next one. If none comes, the playlist has ended.
sub _trackEnded {
	my ($s) = @_;

	$s->{playing}   = 0;
	$s->{streaming} = 0;
	_stat($s, 'STMd');

	my $seq = $s->{seq};
	Slim::Utils::Timers::killTimers($s, \&_underrun);
	Slim::Utils::Timers::setTimer($s, Time::HiRes::time() + UNDERRUN_WAIT, \&_underrun, $seq);
}

sub _underrun {
	my ($s, $seq) = @_;
	_stat($s, 'STMu') if $s->{sock} && ($s->{seq} || 0) == $seq;
}

sub _elapsed {
	my ($s) = @_;
	my $elapsed = $s->{elapsed} || 0;
	$elapsed += Time::HiRes::time() - $s->{elapsedAt} if $s->{playing} && $s->{elapsedAt};
	return $elapsed;
}

# Drop browsers that stopped polling (tab closed, laptop asleep).
sub _reap {
	my $cutoff = Time::HiRes::time() - SESSION_TTL;

	for my $s (values %sessions) {
		next if $s->{poll} || $s->{lastSeen} > $cutoff;
		main::INFOLOG && $log->is_info && $log->info("$s->{id}: browser went away");
		_endSession($s);
	}

	Slim::Utils::Timers::setTimer(undef, Time::HiRes::time() + 10, \&_reap);
}

# Players report their status about once a second while a stream is active
# (squeezelite does the same). LMS uses it for the elapsed time it shows.
sub _tick {
	for my $s (values %sessions) {
		_stat($s, 'STMt') if $s->{sock} && ($s->{streaming} || $s->{playing});
	}

	Slim::Utils::Timers::setTimer(undef, Time::HiRes::time() + 1, \&_tick);
}

sub _endSession {
	my ($s) = @_;
	_flush($s);
	_disconnect($s);
	Slim::Utils::Timers::killTimers($s, \&_flush);
	delete $sessions{ $s->{id} };
}

# --- SlimProto side ----------------------------------------------------------

sub _connect {
	my ($s) = @_;

	my $addr = $main::localClientNetAddr;
	$addr = '127.0.0.1' if !$addr || $addr eq '0.0.0.0';

	my $sock = IO::Socket::INET->new(
		PeerAddr => $addr,
		PeerPort => SLIMPROTO,
		Proto    => 'tcp',
		Timeout  => 2,
	);

	if (!$sock) {
		$log->error("$s->{id}: can't connect to SlimProto on $addr: $!");
		return;
	}

	$sock->blocking(0);
	binmode $sock;

	$s->{sock}      = $sock;
	$s->{buf}       = '';
	$s->{start}     = Time::HiRes::time();
	$s->{streaming} = $s->{playing} = $s->{started} = 0;
	$s->{elapsed}   = 0;
	$bySocket{$sock} = $s;

	Slim::Networking::Select::addRead($sock, \&_read);

	my @mac = split /:/, $s->{id};
	my $uuid = join '', @mac, ('0') x 20;

	my $helo = pack('CCH2H2H2H2H2H2H32nNNA2',
		DEVICE_ID, 1, @mac, $uuid,
		0,          # wlan channel list / flags
		0, 0,       # bytes received
		'EN',
	) . CAPABILITIES;

	main::INFOLOG && $log->is_info && $log->info("$s->{id}: connecting as a player");

	_send($s, 'HELO', $helo);
}

sub _disconnect {
	my ($s) = @_;

	my $sock = delete $s->{sock} or return;

	Slim::Networking::Select::removeRead($sock);
	Slim::Networking::Select::removeWrite($sock);
	delete $bySocket{$sock};
	Slim::Utils::Timers::killTimers($s, \&_underrun);
	close $sock;

	$s->{streaming} = $s->{playing} = 0;
}

sub _send {
	my ($s, $op, $data) = @_;
	return unless $s->{sock};

	my $frame = $op . pack('N', length $data) . $data;
	Slim::Networking::Select::writeNoBlock($s->{sock}, \$frame);
}

sub _read {
	my ($sock) = @_;

	my $s = $bySocket{$sock} or return;

	my $bytes = sysread($sock, my $chunk, 65536);

	if (!defined $bytes) {
		return if $!{EAGAIN} || $!{EWOULDBLOCK} || $!{EINTR};
	}

	if (!$bytes) {
		main::INFOLOG && $log->is_info && $log->info("$s->{id}: server closed the player connection");
		_disconnect($s);
		_queue($s, { cmd => 'stop' });
		return;
	}

	$s->{buf} .= $chunk;

	# Server -> player frames: 2 byte length, 4 byte opcode, payload.
	while (length $s->{buf} >= 2) {
		my $len = unpack 'n', $s->{buf};
		last if length $s->{buf} < $len + 2;

		my $frame = substr($s->{buf}, 2, $len);
		substr($s->{buf}, 0, $len + 2, '');

		_frame($s, substr($frame, 0, 4), substr($frame, 4));
		last unless $s->{sock};
	}
}

sub _frame {
	my ($s, $op, $data) = @_;

	if ($op eq 'strm') {
		_strm($s, $data);
	}
	elsif ($op eq 'audg' && length $data >= 18) {
		my ($left, $right) = (unpack 'NNCCNN', $data)[4, 5];
		my $gain = ($left > $right ? $left : $right) / 65536;
		_queue($s, { cmd => 'volume', gain => $gain + 0 });
	}
	elsif ($op eq 'setd') {
		_setd($s, $data);
	}
	else {
		main::DEBUGLOG && $log->is_debug && $log->debug("$s->{id}: ignoring $op frame");
	}
}

sub _strm {
	my ($s, $data) = @_;

	my ($cmd, $autostart, $format, $interval, $port, $ip) =
		(unpack 'aaaaaaaCCCaCCCNnN', $data)[0, 1, 2, 14, 15, 16];

	if ($cmd eq 't') {
		# Heartbeat. $interval carries the server timestamp to echo back.
		_stat($s, 'STMt', $interval);
	}
	elsif ($cmd eq 's') {
		my $request = substr($data, 24);
		my ($path) = $request =~ m{^GET\s+(\S+)};

		if (!$path) {
			$log->error("$s->{id}: unexpected stream request: $request");
			return;
		}

		my $url = $ip ? sprintf('http://%s:%d%s', inet_ntoa(pack 'N', $ip), $port, $path) : $path;

		Slim::Utils::Timers::killTimers($s, \&_underrun);

		$s->{seq}++;
		$s->{streaming} = 1;
		$s->{playing}   = $s->{started} = 0;
		$s->{elapsed}   = 0;

		_queue($s, {
			cmd       => 'play',
			url       => $url,
			seq       => $s->{seq},
			format    => $format,
			autostart => ($autostart eq '1' || $autostart eq '3') ? 1 : 0,
		});

		_stat($s, 'STMc');
	}
	elsif ($cmd eq 'p') {
		if ($interval) {
			_queue($s, { cmd => 'pauseFor', ms => $interval });
			return;
		}
		$s->{elapsed}   = _elapsed($s);
		$s->{elapsedAt} = Time::HiRes::time();
		$s->{playing}   = 0;
		_queue($s, { cmd => 'pause' });
		_stat($s, 'STMp');
	}
	elsif ($cmd eq 'u') {
		_queue($s, { cmd => 'unpause' });
		_stat($s, 'STMr');
	}
	elsif ($cmd eq 'q' || $cmd eq 'f') {
		Slim::Utils::Timers::killTimers($s, \&_underrun);
		$s->{seq}++;
		$s->{streaming} = $s->{playing} = $s->{started} = 0;
		$s->{elapsed}   = 0;
		_queue($s, { cmd => 'stop' });
		_stat($s, 'STMf');
	}
}

# setd 0 is the player name. A bare id is a query; with a value, LMS is
# telling us the (possibly renamed) name.
sub _setd {
	my ($s, $data) = @_;

	my $id = unpack 'C', $data;
	return unless defined $id && $id == 0;

	if (length $data > 1) {
		my $name = unpack 'x Z*', $data;
		_send($s, 'SETD', pack('CZ*', 0, $name));

		utf8::decode($name);
		$s->{name} = $name;
		_queue($s, { cmd => 'name', name => $name });
		return;
	}

	# First connection: offer the browser's suggested name. Otherwise send
	# nothing, and LMS replies with the name it has stored. Before asking, LMS
	# stores the model name as a placeholder, so that counts as "no name".
	my $client = Slim::Player::Client::getClient($s->{id});
	my $stored = $client && $serverPrefs->client($client)->get('playername');
	$stored = undef if $stored && $stored =~ /^\Q@{[ $client->modelName ]}\E(?: \d+)?$/;
	my $name   = (!$stored && $s->{name}) ? Slim::Utils::Unicode::utf8encode($s->{name}) : '';

	_send($s, 'SETD', pack('CZ*', 0, $name));

	_queue($s, { cmd => 'name', name => $stored || $s->{name} }) if $stored || $s->{name};
}

sub _stat {
	my ($s, $event, $serverTimestamp) = @_;

	my $elapsed = _elapsed($s);
	my $jiffies = int((Time::HiRes::time() - $s->{start}) * 1000) & 0xffffffff;

	my $data = pack('a4CCCNNNNnNNNNnNNn',
		$event,
		0, 0, 0,                                       # num_crlf, mas_initialized, mas_mode
		BUFFER_SIZE, $s->{streaming} ? BUFFER_SIZE / 2 : 0,
		0, 0,                                          # bytes received (high, low)
		0xffff,                                        # signal strength: wired
		$jiffies,
		OUTPUT_SIZE, $s->{playing} ? OUTPUT_SIZE / 2 : 0,
		int($elapsed),
		0,                                             # voltage
		int($elapsed * 1000) & 0xffffffff,
		$serverTimestamp || 0,
		0,                                             # error code
	);

	main::DEBUGLOG && $log->is_debug && $event ne 'STMt' && $log->debug(sprintf('%s: %s elapsed %.1f', $s->{id}, $event, $elapsed));

	_send($s, 'STAT', $data);
}

1;
