package Plugins::BrowserPlayer::MaterialHook;

# Loads player.js into the Material skin, so every browser with Material open
# becomes a player.
#
# Material 6.5.1+ lets plugins register scripts (registerPluginJS). Older
# versions only run <prefsdir>/material-skin/custom.js on every page load (meant
# for user customisations): there we keep a marked block that adds a <script>
# tag for player.js, leaving anything else in the file alone. With the API
# available, that block is removed again.
#
# merge() is a pure function (no LMS calls at load time) so tests can use it
# with plain perl.
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License,
# version 2.

use strict;

use File::Basename qw(dirname);
use File::Spec::Functions qw(catdir catfile);

use constant BEGIN_MARK => '// >>> Browser Player plugin';
use constant END_MARK   => '// <<< Browser Player plugin';

# The block for a given script URL.
sub block {
	my ($src) = @_;

	return join "\n",
		BEGIN_MARK . ' (added automatically, safe to delete if you remove the plugin)',
		'(function () {',
		'	var s = document.createElement("script");',
		"	s.src = \"$src\";",
		'	document.head.appendChild(s);',
		'})();',
		END_MARK,
		'';
}

# Return $content with our block replaced by $block (or added at the end).
# With $block undef or empty, the block is removed.
sub merge {
	my ($content, $block) = @_;

	$content = '' unless defined $content;

	my $begin = quotemeta BEGIN_MARK;
	my $end   = quotemeta END_MARK;
	$content =~ s/^$begin.*?$end[^\n]*(?:\n|\z)//msg;

	if (defined $block && length $block) {
		$content .= "\n" if length $content && $content !~ /\n\z/;
		$content .= $block;
	}

	return $content;
}

# Called from postinitPlugin, once Material (if installed) has loaded.
# Returns how the script was added: 'api', 'custom.js' or '' (no Material).
sub install {
	my $material = 'Plugins::MaterialSkin::Plugin';
	return '' unless $material->can('initPlugin');

	my $log = Slim::Utils::Log::logger('plugin.browserplayer');

	# Version the script URL by its modification time, so browsers fetch the
	# new player.js after the plugin is updated.
	my $script = catfile(dirname(__FILE__), 'HTML', 'EN', 'plugins', 'BrowserPlayer', 'player.js');
	my $path = 'plugins/BrowserPlayer/player.js?v=' . ((stat $script)[9] || time);

	# A plain function, not a class method: it takes the path as its first argument.
	if (my $register = $material->can('registerPluginJS')) {
		$register->($path);
		_writeCustomJs($log, undef);
		main::INFOLOG && $log->is_info && $log->info("Registered $path with Material");
		return 'api';
	}

	_writeCustomJs($log, block("/$path"));
	return 'custom.js';
}

# Put $block into Material's custom.js (or take ours out, with $block undef).
sub _writeCustomJs {
	my ($log, $block) = @_;

	my $dir  = catdir(Slim::Utils::Prefs::dir(), 'material-skin');
	my $file = catfile($dir, 'custom.js');

	my $current = '';
	if (-e $file) {
		open my $in, '<:raw', $file or do {
			$log->error("Can't read $file: $!");
			return 0;
		};
		local $/;
		$current = <$in>;
		close $in;
	}

	my $wanted = merge($current, $block);
	return 0 if $wanted eq $current;

	if (!-d $dir && !mkdir $dir) {
		$log->error("Can't create $dir: $!");
		return 0;
	}

	open my $out, '>:raw', "$file.tmp" or do {
		$log->error("Can't write $file.tmp: $!");
		return 0;
	};
	print $out $wanted;
	close $out;

	if (!rename "$file.tmp", $file) {
		$log->error("Can't replace $file: $!");
		unlink "$file.tmp";
		return 0;
	}

	main::INFOLOG && $log->is_info && $log->info(($block ? 'Added the player script to ' : 'Removed the player script from ') . $file);
	return 1;
}

1;
