package Plugins::BrowserPlayer::Plugin;

# BrowserPlayer - Use any web browser as a Lyrion player.
#
# Every browser with the Material skin open shows up as a player in every
# Lyrion app. See MaterialHook.pm and Bridge.pm for how it works.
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

# After every plugin's initPlugin, so Material (if installed) has loaded.
sub postinitPlugin {
	require Plugins::BrowserPlayer::MaterialHook;
	Plugins::BrowserPlayer::MaterialHook::install();
}

sub shutdownPlugin {
	Plugins::BrowserPlayer::Bridge::shutdown();
}

sub getDisplayName { 'PLUGIN_BROWSERPLAYER' }

1;
