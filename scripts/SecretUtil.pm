package SecretUtil;
use strict;
use warnings;
use Exporter 'import';
use File::Basename qw(dirname);
use File::Spec;
use JSON::PP;

our @EXPORT_OK = qw(fetch_token fetch_deploy_tokens);

# Resolves an email to a single locally configured 1Password user ID.
# @param $bin 1Password CLI executable.
# @param $email Account email address.
# @return User ID, or undef when the account cannot be uniquely resolved.
sub account_for_email {
    my ($bin, $email) = @_;
    open my $pipe, '-|', $bin, 'account', 'list', '--format', 'json' or do {
        warn "Error: Cannot execute 1Password CLI '$bin': $!\n";
        return undef;
    };
    my $output = do { local $/; <$pipe> };
    unless (close $pipe) {
        warn "Error: 1Password CLI could not list accounts.\n";
        return undef;
    }
    my $accounts = eval { JSON::PP->new->utf8->decode($output // '') };
    if ($@ || ref($accounts) ne 'ARRAY') {
        warn "Error: 1Password CLI returned invalid account data.\n";
        return undef;
    }
    my @matches = grep {
        ref($_) eq 'HASH' && defined $_->{email} && lc($_->{email}) eq lc($email)
    } @$accounts;
    if (@matches != 1 || !defined $matches[0]{user_uuid} || $matches[0]{user_uuid} eq '') {
        warn "Error: OP_ACCOUNT_EMAIL must match exactly one 1Password account with a user ID.\n";
        return undef;
    }
    return $matches[0]{user_uuid};
}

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
    local $ENV{OP_ACCOUNT} = $ENV{OP_ACCOUNT};
    if ((!defined $ENV{OP_ACCOUNT} || $ENV{OP_ACCOUNT} eq '')
        && defined $ENV{OP_ACCOUNT_EMAIL} && $ENV{OP_ACCOUNT_EMAIL} ne '') {
        $ENV{OP_ACCOUNT} = account_for_email($bin, $ENV{OP_ACCOUNT_EMAIL});
        return undef unless defined $ENV{OP_ACCOUNT};
    }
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

# Fetches missing deployment tokens together and leaves overrides unchanged.
# @return True on success, or undef without modifying tokens on failure.
sub fetch_deploy_tokens {
    my @settings = (
        ['GITHUB_TOKEN', 'OP_ITEM_GITHUB'],
        ['CURSEFORGE_API_TOKEN', 'OP_ITEM_CURSEFORGE'],
    );
    my @missing = grep { !defined $ENV{$_->[0]} || $ENV{$_->[0]} !~ /\S/ } @settings;
    return 1 unless @missing;

    for my $name ('OP_CLI_BIN', 'OP_VAULT', 'OP_FIELD', map { $_->[1] } @missing) {
        die "Error: Required setting $name is missing. Check scripts/defaults.env.\n"
            unless defined $ENV{$name} && length $ENV{$name};
    }

    my $output;
    {
        local %ENV = %ENV;
        # Only resolve the references required by this release.
        delete @ENV{grep { defined $ENV{$_} && $ENV{$_} =~ m{\Aop://} } keys %ENV};
        for my $setting (@missing) {
            $ENV{$setting->[0]} = "op://$ENV{OP_VAULT}/$ENV{$setting->[1]}/$ENV{OP_FIELD}";
        }
        my $helper = File::Spec->catfile(dirname(__FILE__), 'fetch-deploy-tokens.pl');
        open my $pipe, '-|', $^X, $helper,
            map { $_->[0] } @missing or do {
                warn "Error: Cannot execute deployment token helper: $!\n";
                return undef;
            };
        $output = do { local $/; <$pipe> };
        unless (close $pipe) {
            warn "Error: Could not retrieve deployment tokens.\n";
            return undef;
        }
    }
    my $tokens = eval { JSON::PP->new->utf8->decode($output // '') };
    if ($@ || ref($tokens) ne 'HASH') {
        warn "Error: 1Password CLI returned invalid deployment token data.\n";
        return undef;
    }
    for my $setting (@missing) {
        my $name = $setting->[0];
        if (!defined $tokens->{$name} || ref($tokens->{$name}) || $tokens->{$name} !~ /\S/
            || $tokens->{$name} =~ m{\Aop://}) {
            warn "Error: 1Password returned an invalid or empty field for $name.\n";
            return undef;
        }
        $tokens->{$name} =~ s/^\s+|\s+$//g;
    }
    $ENV{$_->[0]} = $tokens->{$_->[0]} for @missing;
    return 1;
}

1;
