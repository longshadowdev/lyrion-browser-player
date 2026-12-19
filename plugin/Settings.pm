package Plugins::BrowserPlayer::Settings;

# Settings > Plugins > Browser Player: explains how to open the player page
# and lists the browsers that are connected right now.

use strict;

use base qw(Slim::Web::Settings);

sub name {
	return Slim::Web::HTTP::CSRF->protectName('PLUGIN_BROWSERPLAYER');
}

sub page {
	return Slim::Web::HTTP::CSRF->protectURI('plugins/BrowserPlayer/settings/basic.html');
}

sub handler {
	my ( $class, $client, $params, $callback, @args ) = @_;

	$params->{browsers} = [
		sort { lc $a->{name} cmp lc $b->{name} }
		map {
			my $player = Slim::Player::Client::getClient($_->{id});
			{ id => $_->{id}, name => ($player ? $player->name : $_->{name}) || $_->{id} };
		} Plugins::BrowserPlayer::Bridge::sessions()
	];

	return $class->SUPER::handler( $client, $params, $callback, @args );
}

1;
