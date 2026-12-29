#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use SecretUtil ();

die "Error: Deployment token helper output must be captured privately.\n" if -t STDOUT;
die "Error: Invalid deployment token request.\n"
    unless @ARGV && !grep { $_ ne 'GITHUB_TOKEN' && $_ ne 'CURSEFORGE_API_TOKEN' } @ARGV;

my $bin = $ENV{OP_CLI_BIN};
die "Error: Required setting OP_CLI_BIN is missing.\n" unless defined $bin && length $bin;
if ((!defined $ENV{OP_ACCOUNT} || $ENV{OP_ACCOUNT} eq '')
    && defined $ENV{OP_ACCOUNT_EMAIL} && $ENV{OP_ACCOUNT_EMAIL} ne '') {
    $ENV{OP_ACCOUNT} = SecretUtil::account_for_email($bin, $ENV{OP_ACCOUNT_EMAIL});
    die "Error: Cannot resolve 1Password account.\n" unless defined $ENV{OP_ACCOUNT};
}

# Masking is disabled only for the private pipe to the calling process.
exec $bin, 'run', '--no-masking', '--', $^X, '-MJSON::PP', '-e',
    'print JSON::PP->new->utf8->encode({ map { $_ => $ENV{$_} } @ARGV })', @ARGV;
die "Error: Cannot execute 1Password CLI '$bin': $!\n";
