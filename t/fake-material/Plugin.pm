package Plugins::MaterialSkin::Plugin;

# Test stand-in for the Material skin (CDrummond/lms-material). It copies only
# what Browser Player relies on:
#   - a skin called "material" (HTML/material/index.html, served at /material/)
#   - registerPluginJS / getPluginJS (Material 6.5.1+), with the same calling
#     convention: registerPluginJS($path) is a plain function
#   - material/custom.js served from <prefsdir>/material-skin/custom.js
# FAKE_MATERIAL_MODE=old leaves out registerPluginJS, like Material < 6.5.1.

use strict;

use base qw(Slim::Plugin::Base);

use HTTP::Status qw(RC_OK);

my @PLUGIN_JS;

if (($ENV{FAKE_MATERIAL_MODE} || 'api') ne 'old') {
	no strict 'refs';
	*{'Plugins::MaterialSkin::Plugin::registerPluginJS'} = sub {
		my $js = shift;
		push @PLUGIN_JS, $js if $js =~ m{^plugins/};
	};
}

sub getPluginJS { \@PLUGIN_JS }

sub initPlugin {
	my $class = shift;
	Slim::Web::Pages->addRawFunction(qr{material/custom\.js}i, \&_customJs);
	$class->SUPER::initPlugin(@_);
}

sub _customJs {
	my ($httpClient, $response) = @_;

	my $file = Slim::Utils::Prefs::dir() . '/material-skin/custom.js';
	my $body = '';
	if (open my $fh, '<:raw', $file) { local $/; $body = <$fh>; close $fh }

	$response->code(RC_OK);
	$response->content_type('application/javascript');
	$response->header('Cache-Control' => 'no-cache');
	$response->content_length(length $body);
	Slim::Web::HTTP::addHTTPResponse($httpClient, $response, \$body);
}

1;
