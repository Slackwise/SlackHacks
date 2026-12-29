#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use Getopt::Long qw(GetOptionsFromArray);
use ScriptOutput qw(status_info status_success install_error_styling);
use SecretUtil qw(fetch_deploy_tokens);

install_error_styling();

my @options = @ARGV;
my ($dry_run, $rerelease);
GetOptionsFromArray(\@options, 'dry-run|n' => \$dry_run, 'rerelease' => \$rerelease)
    or die "Usage: $0 [--dry-run] [--rerelease]\n";
die "Error: Unexpected arguments: @options\n" if @options;
die "Error: Required setting TOC_FILE is missing. Check scripts/defaults.env.\n"
    unless defined $ENV{TOC_FILE} && length $ENV{TOC_FILE};
die "Error: $ENV{TOC_FILE} not found.\n" unless -f $ENV{TOC_FILE};

unless ($dry_run) {
    status_info("Fetching deployment tokens...");
    fetch_deploy_tokens() or die "Error: Failed to retrieve deployment tokens.\n";
    status_success("Deployment tokens ready.");
}

for my $publication (['GitHub', 'publish-github.pl'], ['CurseForge', 'publish-curseforge.pl']) {
    status_info("=== Publishing to $publication->[0] ===");
    system($^X, "$FindBin::Bin/$publication->[1]", @ARGV) == 0
        or die "Error: $publication->[0] publishing failed.\n";
}
status_success("=== Publishing Complete ===");
