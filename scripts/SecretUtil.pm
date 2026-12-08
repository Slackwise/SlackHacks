package SecretUtil;
use strict;
use warnings;
use Exporter 'import';

our @EXPORT_OK = qw(fetch_token);

# Returns an environment token or reads the configured field from 1Password.
# @param $env_name Environment variable containing an optional token override.
# @param $item_setting Environment variable containing the 1Password item name.
# @return Token string, or undef when retrieval fails.
sub fetch_token {
    my ($env_name, $item_setting) = @_;
    return $ENV{$env_name} if defined $ENV{$env_name} && $ENV{$env_name} =~ /\S/;

    for my $name ('OP_CLI_BIN', 'OP_VAULT', $item_setting, 'OP_FIELD') {
        die "Error: Required setting $name is missing. Check scripts/defaults.env.\n"
            unless defined $ENV{$name} && length $ENV{$name};
    }

    my $reference = "op://$ENV{OP_VAULT}/$ENV{$item_setting}/$ENV{OP_FIELD}";
    my $bin = $ENV{OP_CLI_BIN};
    open my $pipe, '-|', $bin, 'read', $reference or do {
        warn "Error: Cannot execute 1Password CLI '$bin': $!\n";
        return undef;
    };
    my $output = do { local $/; <$pipe> };
    unless (close $pipe) {
        warn "Error: 1Password CLI could not read the configured item for $env_name.\n";
        return undef;
    }
    $output =~ s/^\s+|\s+$//g if defined $output;
    if (!defined $output || $output eq '') {
        warn "Error: 1Password returned an empty field for $env_name.\n";
        return undef;
    }
    return $output;
}

1;
