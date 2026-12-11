#!/usr/bin/env perl
use strict;
use warnings;
use Test::More;
use FindBin;
use lib $FindBin::Bin;
use File::Spec;
use File::Temp qw(tempdir);
use SecretUtil qw(fetch_token);
use ChangelogUtil ();

my $dir = tempdir('slackhacks-secret-XXXXXX', TMPDIR => 1, CLEANUP => 1);
my $mock = File::Spec->catfile($dir, 'mock op');
my $log = File::Spec->catfile($dir, 'args');
open my $fh, '>', $mock or die "Cannot write mock CLI: $!";
print {$fh} <<'MOCK';
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$MOCK_OP_LOG"
if [ "$1" = account ]; then
    printf '%s' "$MOCK_OP_ACCOUNTS"
    exit "${MOCK_ACCOUNT_STATUS:-0}"
fi
if [ -n "$MOCK_ACCOUNT_LOG" ]; then
    printf '%s' "$OP_ACCOUNT" > "$MOCK_ACCOUNT_LOG"
fi
printf '%s' "$MOCK_OP_OUTPUT"
exit "${MOCK_OP_STATUS:-0}"
MOCK
close $fh;
chmod 0755, $mock or die "Cannot make mock CLI executable: $!";

local %ENV = (%ENV,
    OP_CLI_BIN => $mock, OP_VAULT => 'Personal Vault',
    OP_ITEM_GITHUB => 'GitHub token', OP_ITEM_CURSEFORGE => 'CurseForge token',
    OP_FIELD => 'Credentials/Secret', MOCK_OP_LOG => $log,
    MOCK_OP_OUTPUT => "test-secret\n", MOCK_OP_STATUS => 0,
);
delete @ENV{qw(GITHUB_TOKEN CURSEFORGE_API_TOKEN OP_ACCOUNT OP_ACCOUNT_EMAIL)};

is(fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'test-secret', 'reads GitHub token');
is(fetch_token('CURSEFORGE_API_TOKEN', 'OP_ITEM_CURSEFORGE'), 'test-secret', 'reads CurseForge token');
open my $args, '<', $log or die "Cannot read mock CLI arguments: $!";
my @args = <$args>;
close $args;
is_deeply(\@args, [
    "read\n", "op://Personal Vault/GitHub token/Credentials/Secret\n",
    "read\n", "op://Personal Vault/CurseForge token/Credentials/Secret\n",
], 'passes each secret reference as a single argument');

$ENV{GITHUB_TOKEN} = 'environment-token';
$ENV{OP_CLI_BIN} = 'missing-cli';
is(fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'environment-token', 'environment token takes precedence');

delete $ENV{GITHUB_TOKEN};
$ENV{OP_CLI_BIN} = $mock;
$ENV{MOCK_OP_STATUS} = 1;
my @warnings;
{
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    ok(!defined fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'failed CLI does not return stdout');
}
like(join('', @warnings), qr/1Password CLI could not read/, 'failed CLI is reported');
unlike(join('', @warnings), qr/test-secret/, 'failed CLI stdout is not exposed');

$ENV{MOCK_OP_STATUS} = 0;
$ENV{MOCK_OP_OUTPUT} = " \n";
@warnings = ();
{
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    ok(!defined fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'empty field is rejected');
}
like(join('', @warnings), qr/empty field/, 'empty field is reported');

$ENV{MOCK_OP_OUTPUT} = "test-secret\n";
$ENV{OP_ACCOUNT_EMAIL} = 'USER@example.invalid';
$ENV{MOCK_OP_ACCOUNTS} = '[{"email":"user@example.invalid","user_uuid":"selected-user"}]';
$ENV{MOCK_ACCOUNT_LOG} = File::Spec->catfile($dir, 'account');
is(fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'test-secret', 'resolves account by email');
open my $account_fh, '<', $ENV{MOCK_ACCOUNT_LOG} or die "Cannot read account log: $!";
my $account = do { local $/; <$account_fh> };
close $account_fh;
is($account, 'selected-user', 'passes resolved user ID to 1Password');
ok(!defined $ENV{OP_ACCOUNT}, 'resolved user ID does not alter the caller environment');

for my $case (
    ['[]', qr/exactly one/, 'missing account'],
    ['[{"email":"user@example.invalid","user_uuid":"a"},{"email":"USER@example.invalid","user_uuid":"b"}]',
        qr/exactly one/, 'ambiguous email'],
    ['invalid json', qr/invalid account data/, 'invalid account list'],
) {
    $ENV{MOCK_OP_ACCOUNTS} = $case->[0];
    @warnings = ();
    {
        local $SIG{__WARN__} = sub { push @warnings, @_ };
        ok(!defined fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), "$case->[2] fails");
    }
    like(join('', @warnings), $case->[1], "$case->[2] is reported");
}

$ENV{OP_ACCOUNT} = 'explicit-user';
is(fetch_token('GITHUB_TOKEN', 'OP_ITEM_GITHUB'), 'test-secret', 'explicit account bypasses email resolution');
delete @ENV{qw(OP_ACCOUNT OP_ACCOUNT_EMAIL)};

my $copilot = File::Spec->catfile($dir, 'mock-copilot');
my $copilot_token = File::Spec->catfile($dir, 'copilot-token');
open my $copilot_fh, '>', $copilot or die "Cannot write mock Copilot CLI: $!";
print {$copilot_fh} <<'MOCK';
#!/usr/bin/env bash
printf '%s|%s|%s' "${GITHUB_TOKEN-unset}" "${COPILOT_GITHUB_TOKEN-unset}" "${GH_TOKEN-unset}" > "$MOCK_COPILOT_TOKEN"
printf '### General\n- Test entry\n'
exit "${MOCK_COPILOT_STATUS:-0}"
MOCK
close $copilot_fh;
chmod 0755, $copilot or die "Cannot make mock Copilot CLI executable: $!";
$ENV{MOCK_COPILOT_TOKEN} = $copilot_token;
$ENV{GITHUB_TOKEN} = 'release-token';
delete @ENV{qw(COPILOT_GITHUB_TOKEN GH_TOKEN)};
my ($entries, $captured);
{
    no warnings 'redefine';
    local *ChangelogUtil::ensure_copilot_ready = sub { return $copilot };
    local *STDOUT;
    open STDOUT, '>', \$captured or die "Cannot capture output: $!";
    $entries = ChangelogUtil::copilot_entries('Addon', '1', ['General: test'], undef);
}
is($entries, "### General\n- Test entry\n", 'changelog receives Copilot output');
open my $token_fh, '<', $copilot_token or die "Cannot read mock Copilot token: $!";
my $token = do { local $/; <$token_fh> };
close $token_fh;
is($token, 'unset|unset|unset', 'release token does not override Copilot login');
is($ENV{GITHUB_TOKEN}, 'release-token', 'release token remains available to the caller');

@warnings = ();
{
    no warnings 'redefine';
    local *ChangelogUtil::ensure_copilot_ready = sub { return $copilot };
    local $ENV{GITHUB_TOKEN};
    delete $ENV{GITHUB_TOKEN};
    local $ENV{OP_CLI_BIN} = 'missing-cli';
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    local *STDOUT;
    open STDOUT, '>', \$captured or die "Cannot capture output: $!";
    $entries = ChangelogUtil::copilot_entries('Addon', '1', ['General: test'], undef);
}
is($entries, "### General\n- Test entry\n", 'Copilot login does not require a 1Password token');
is_deeply(\@warnings, [], 'Copilot login does not attempt 1Password');
is($ENV{GITHUB_TOKEN}, 'release-token', 'missing-token invocation restores caller environment');

$ENV{COPILOT_GITHUB_TOKEN} = 'copilot-token';
$ENV{GH_TOKEN} = 'gh-token';
$ENV{MOCK_COPILOT_STATUS} = 1;
@warnings = ();
{
    no warnings 'redefine';
    local *ChangelogUtil::ensure_copilot_ready = sub { return $copilot };
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    local *STDOUT;
    open STDOUT, '>', \$captured or die "Cannot capture output: $!";
    $entries = ChangelogUtil::copilot_entries('Addon', '1', ['General: test'], undef);
}
ok(!defined $entries, 'failed Copilot output is rejected');
like(join('', @warnings), qr/Copilot CLI failed/, 'Copilot failure is reported');
open $token_fh, '<', $copilot_token or die "Cannot read mock Copilot token: $!";
$token = do { local $/; <$token_fh> };
close $token_fh;
is($token, 'unset|copilot-token|gh-token', 'explicit Copilot authentication remains available');

done_testing();
