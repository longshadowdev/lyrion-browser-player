package Plugins::__NAME__::Importer;

# Optional post-scan hook. Delete this file and the <importmodule> line in
# install.xml if your plugin doesn't need to touch the library database.
#
# This module runs in the SCANNER process (scanner.pl), not the server:
# - main::SCANNER is true, there is no web UI, no players, no event loop.
# - Prefs are read from the same YAML files the server writes.
# - Use Slim::Schema->dbh for SQL. Keep it fast: it blocks the scan.

use strict;

use Slim::Music::Import;
use Slim::Utils::Log;
use Slim::Utils::Prefs;
use Slim::Utils::Progress;

my $log   = logger('plugin.__LCNAME__');
my $prefs = preferences('plugin.__LCNAME__');

sub initPlugin {
	my $class = shift;

	# Don't run on single-folder scans unless you have to.
	return if main::SCANNER && $ARGV[-1] && 'onlinelibrary' ne $ARGV[-1];

	Slim::Music::Import->addImporter( $class, {
		type   => 'post',   # run after the file/online importers
		weight => 95,       # lower runs earlier; VirtualLibraries is 100
		onlineLibraryOnly => 1, # also run on online-library-only scans (Spotty etc.)
		'use'  => 1,
	} );
}

sub startScan {
	my $class = shift;

	my $dbh = Slim::Schema->dbh or return;

	my ($count) = $dbh->selectrow_array('SELECT COUNT(*) FROM albums');

	main::INFOLOG && $log->is_info && $log->info("Post-scan hook: $count albums in library");

	# Report progress if you do real work:
	# my $progress = Slim::Utils::Progress->new({ type => 'importer', name => 'plugin___LCNAME__', total => $n, bar => 1 });
	# $progress->update($label) for each item; $progress->final when done.

	Slim::Music::Import->endImporter($class);
}

1;
