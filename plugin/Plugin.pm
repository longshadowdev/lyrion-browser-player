package Plugins::BrowserPlayer::Plugin;

# BrowserPlayer - Use any web browser as a Lyrion player.
#
# Open http://<server>:9000/browserplayer in a browser and that browser shows
# up as a player in every Lyrion app. See Bridge.pm for how it works.
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License,
# version 2.

use strict;

use base qw(Slim::Plugin::Base);

use Slim::Utils::Log;

my $log = Slim::Utils::Log->addLogCategory({
	category     => 'plugin.browserplayer',
	defaultLevel => 'WARN',
	description  => 'PLUGIN_BROWSERPLAYER',
});

sub initPlugin {
	my $class = shift;

	require Plugins::BrowserPlayer::Bridge;
	Plugins::BrowserPlayer::Bridge::init();

	if ( main::WEBUI ) {
		require Plugins::BrowserPlayer::Settings;
		Plugins::BrowserPlayer::Settings->new();
	}

	$class->SUPER::initPlugin(@_);
}

sub shutdownPlugin {
	Plugins::BrowserPlayer::Bridge::shutdown();
}

sub getDisplayName { 'PLUGIN_BROWSERPLAYER' }

1;
