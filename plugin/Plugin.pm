package Plugins::__NAME__::Plugin;

# __NAME__ - __DESCRIPTION__
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License,
# version 2.

use strict;

use base qw(Slim::Plugin::Base);

use Slim::Utils::Log;
use Slim::Utils::Prefs;
use Slim::Utils::Strings qw(cstring);

# Log category: enable debug output in Settings > Advanced > Logging,
# or start the server with --debug plugin.__LCNAME__=debug
my $log = Slim::Utils::Log->addLogCategory({
	category     => 'plugin.__LCNAME__',
	defaultLevel => 'WARN',
	description  => 'PLUGIN___UCNAME__',
});

# Prefs live in <prefsdir>/plugin/__LCNAME__.prefs (YAML).
my $prefs = preferences('plugin.__LCNAME__');

$prefs->init({
	greeting => 'Hello',
});

sub initPlugin {
	my $class = shift;

	# Web settings page (Settings > Plugins > __NAME__). Server process only.
	if ( main::WEBUI ) {
		require Plugins::__NAME__::Settings;
		Plugins::__NAME__::Settings->new();
	}

	# Example: add an item to every album's "More" / info menu.
	# Material, the Default web skin, Squeezeplay devices and the CLI
	# (`albuminfo items`) all render info providers.
	Slim::Menu::AlbumInfo->registerInfoProvider( __LCNAME__ => (
		after => 'top',
		func  => \&albumInfoMenu,
	) );

	$class->SUPER::initPlugin(@_);
}

sub getDisplayName { 'PLUGIN___UCNAME__' }

# Return undef to show nothing, or a hashref (or arrayref of hashrefs) of
# XMLBrowser/OPML-style items.
sub albumInfoMenu {
	my ( $client, $url, $album, $remoteMeta, $tags ) = @_;

	return unless $album;

	main::DEBUGLOG && $log->is_debug && $log->debug('Album info menu for album ' . $album->id);

	return {
		type => 'text',
		name => $prefs->get('greeting') . ': ' . $album->title,
	};
}

1;
