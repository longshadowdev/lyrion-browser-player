package Plugins::__NAME__::Settings;

use strict;

use base qw(Slim::Web::Settings);

use Slim::Utils::Log;
use Slim::Utils::Prefs;

my $log   = logger('plugin.__LCNAME__');
my $prefs = preferences('plugin.__LCNAME__');

sub name {
	return Slim::Web::HTTP::CSRF->protectName('PLUGIN___UCNAME__');
}

sub page {
	return Slim::Web::HTTP::CSRF->protectURI('plugins/__NAME__/settings/basic.html');
}

# Prefs listed here are saved automatically from form fields named pref_<name>.
sub prefs {
	return ( $prefs, qw(greeting) );
}

sub handler {
	my ( $class, $client, $params, $callback, @args ) = @_;

	if ( $params->{saveSettings} ) {
		main::INFOLOG && $log->is_info && $log->info('Saving settings');
	}

	return $class->SUPER::handler( $client, $params, $callback, @args );
}

1;
