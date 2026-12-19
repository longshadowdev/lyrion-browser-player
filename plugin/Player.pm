package Plugins::BrowserPlayer::Player;

# A SqueezePlay-type player whose audio output is a web browser.
#
# The browser can only fetch audio from the LMS web server (it has no raw TCP
# sockets and can't follow LMS's direct-streaming requests), so this class
# makes sure LMS always proxies streams through /stream.mp3.
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License,
# version 2.

use strict;

use base qw(Slim::Player::SqueezePlay);

# Never ask the browser to connect to a remote server itself: LMS fetches
# remote streams (radio, streaming services) and relays them.
sub canDirectStream { 0 }

1;
