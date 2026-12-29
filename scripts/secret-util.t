#!/usr/bin/env perl
use strict;
use warnings;
use Test::More;
use FindBin;
use lib $FindBin::Bin;
use File::Spec;
use File::Temp qw(tempdir);
use SecretUtil qw(fetch_token fetch_deploy_tokens);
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
if [ "$1" = run ]; then
    printf '%s\n%s\n' "${GITHUB_TOKEN-unset}" "${CURSEFORGE_API_TOKEN-unset}" >> "$MOCK_OP_LOG"
    if [ -n "${MOCK_ACCOUNT_LOG:-}" ]; then printf '%s' "$OP_ACCOUNT" > "$MOCK_ACCOUNT_LOG"; fi
    [ "${MOCK_OP_STATUS:-0}" = 0 ] || exit "$MOCK_OP_STATUS"
    case "${GITHUB_TOKEN-unset}" in op://*) export GITHUB_TOKEN="$MOCK_GITHUB_OUTPUT";; esac
    case "${CURSEFORGE_API_TOKEN-unset}" in op://*) export CURSEFORGE_API_TOKEN="$MOCK_CURSEFORGE_OUTPUT";; esac
    shift 3
    exec "$@"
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

unlink $log;
$ENV{MOCK_GITHUB_OUTPUT} = "github \"secret\"\n";
$ENV{MOCK_CURSEFORGE_OUTPUT} = "curse\\secret\n";
ok(fetch_deploy_tokens(), 'retrieves both tokens together');
is($ENV{GITHUB_TOKEN}, 'github "secret"', 'GitHub token survives JSON encoding');
is($ENV{CURSEFORGE_API_TOKEN}, 'curse\\secret', 'CurseForge token survives JSON encoding');
open $args, '<', $log or die "Cannot read mock CLI arguments: $!";
@args = <$args>;
close $args;
is_deeply([@args[0..4]], [
    "run\n", "--no-masking\n", "--\n", "$^X\n", "-MJSON::PP\n",
], 'uses one op run process for both references');
is(scalar(grep { $_ eq "run\n" } @args), 1, 'one invocation retrieves both tokens');

unlink $log;
delete $ENV{CURSEFORGE_API_TOKEN};
$ENV{GITHUB_TOKEN} = 'override';
ok(fetch_deploy_tokens(), 'retrieves only the missing token');
is($ENV{GITHUB_TOKEN}, 'override', 'preserves existing override');
is($ENV{CURSEFORGE_API_TOKEN}, 'curse\\secret', 'retrieves missing token');
unlink $log;
ok(fetch_deploy_tokens(), 'both overrides need no CLI');
ok(!-e $log, 'does not invoke CLI when tokens are present');

delete @ENV{qw(GITHUB_TOKEN CURSEFORGE_API_TOKEN)};
$ENV{MOCK_OP_STATUS} = 1;
@warnings = ();
{
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    ok(!fetch_deploy_tokens(), 'failed combined retrieval is rejected');
}
like(join('', @warnings), qr/Could not retrieve deployment tokens/, 'combined retrieval failure is reported');
ok(!defined $ENV{GITHUB_TOKEN} && !defined $ENV{CURSEFORGE_API_TOKEN}, 'failure installs neither token');
$ENV{MOCK_OP_STATUS} = 0;
$ENV{MOCK_CURSEFORGE_OUTPUT} = " \n";
@warnings = ();
{
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    ok(!fetch_deploy_tokens(), 'empty combined field is rejected');
}
like(join('', @warnings), qr/empty field for CURSEFORGE_API_TOKEN/, 'empty combined field is identified');
ok(!defined $ENV{GITHUB_TOKEN} && !defined $ENV{CURSEFORGE_API_TOKEN}, 'invalid result installs neither token');
delete @ENV{qw(GITHUB_TOKEN CURSEFORGE_API_TOKEN)};
$ENV{MOCK_CURSEFORGE_OUTPUT} = 'curse-secret';
$ENV{OP_ACCOUNT_EMAIL} = 'user@example.invalid';
$ENV{MOCK_OP_ACCOUNTS} = '[{"email":"user@example.invalid","user_uuid":"selected-user"}]';
ok(fetch_deploy_tokens(), 'combined retrieval resolves the configured account');
open $account_fh, '<', $ENV{MOCK_ACCOUNT_LOG} or die "Cannot read account log: $!";
$account = do { local $/; <$account_fh> };
close $account_fh;
is($account, 'selected-user', 'combined retrieval passes the selected account to op run');
ok(!defined $ENV{OP_ACCOUNT}, 'combined retrieval does not alter the caller account');
delete @ENV{qw(GITHUB_TOKEN CURSEFORGE_API_TOKEN OP_ACCOUNT_EMAIL)};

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
my $entries;
{
    no warnings 'redefine';
    local *ChangelogUtil::ensure_copilot_ready = sub { return $copilot };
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
    $entries = ChangelogUtil::copilot_entries('Addon', '1', ['General: test'], undef);
}
ok(!defined $entries, 'failed Copilot output is rejected');
like(join('', @warnings), qr/Copilot CLI failed/, 'Copilot failure is reported');
open $token_fh, '<', $copilot_token or die "Cannot read mock Copilot token: $!";
$token = do { local $/; <$token_fh> };
close $token_fh;
is($token, 'unset|copilot-token|gh-token', 'explicit Copilot authentication remains available');

my $login_mock = File::Spec->catfile($dir, 'mock-copilot-login');
open my $login_fh, '>', $login_mock or die "Cannot write mock Copilot CLI: $!";
print {$login_fh} <<'MOCK';
#!/usr/bin/env bash
if [ "$1" = login ]; then
    printf 'login\n' >> "$MOCK_LOGIN_LOG"
    if [ "$MOCK_LOGIN_STATUS" = 0 ]; then
        printf 'signed-in' > "$MOCK_LOGIN_MARKER"
    fi
    exit "$MOCK_LOGIN_STATUS"
fi
printf 'prompt\n' >> "$MOCK_LOGIN_LOG"
if [ "$MOCK_LOGIN_MODE" = auth ] && [ ! -f "$MOCK_LOGIN_MARKER" ]; then
    printf 'Error: Authentication failed\n' >&2
    exit 1
fi
if [ "$MOCK_LOGIN_MODE" = auth-retry ]; then
    printf 'Error: Not authenticated\n' >&2
    exit 1
fi
if [ "$MOCK_LOGIN_MODE" = network ]; then
    printf 'Error: Network unavailable\n' >&2
    exit 1
fi
printf '### General\n- Test entry\n'
MOCK
close $login_fh;
chmod 0755, $login_mock or die "Cannot make mock Copilot CLI executable: $!";

# Exercises Copilot authentication with isolated mock state.
# @param $mode Mock prompt behavior.
# @param $interactive Whether login is available.
# @param $login_status Mock login exit status.
# @param $env_token Optional explicit Copilot token.
# @return Generated entries, warnings, and the invoked command sequence.
my $case_number = 0;
sub run_login_case {
    my ($mode, $interactive, $login_status, $env_token) = @_;
    my $base = File::Spec->catfile($dir, 'login-' . ++$case_number);
    local %ENV = (%ENV,
        MOCK_LOGIN_MODE => $mode, MOCK_LOGIN_STATUS => $login_status,
        MOCK_LOGIN_LOG => "$base.log", MOCK_LOGIN_MARKER => "$base.marker",
    );
    delete @ENV{qw(COPILOT_GITHUB_TOKEN GH_TOKEN)};
    $ENV{COPILOT_GITHUB_TOKEN} = $env_token if defined $env_token;
    my $result;
    my @case_warnings;
    {
        no warnings 'redefine';
        local *ChangelogUtil::ensure_copilot_ready = sub { return $login_mock };
        local *ChangelogUtil::copilot_login_available = sub { return $interactive };
        local $SIG{__WARN__} = sub { push @case_warnings, @_ };
        $result = ChangelogUtil::copilot_entries('Addon', '1', ['General: test'], undef);
    }
    open my $log_fh, '<', "$base.log" or die "Cannot read mock Copilot log: $!";
    my @commands = <$log_fh>;
    close $log_fh;
    return ($result, join('', @case_warnings), join('', @commands));
}

my ($result, $warning, $commands) = run_login_case('auth', 1, 0, undef);
is($result, "### General\n- Test entry\n", 'login succeeds and changelog generation is retried');
is($commands, "prompt\nlogin\nprompt\n", 'authentication failure triggers one login and retry');

($result, $warning, $commands) = run_login_case('auth', 1, 1, undef);
ok(!defined $result, 'failed login does not produce a changelog');
is($commands, "prompt\nlogin\n", 'failed login is not retried');
like($warning, qr/Copilot login failed/, 'login failure is reported');

($result, $warning, $commands) = run_login_case('auth-retry', 1, 0, undef);
ok(!defined $result, 'repeated authentication failure does not produce a changelog');
is($commands, "prompt\nlogin\nprompt\n", 'repeated authentication failure is retried only once');
like($warning, qr/Copilot CLI failed/, 'repeated authentication failure is reported');

($result, $warning, $commands) = run_login_case('auth', 0, 0, undef);
is($commands, "prompt\n", 'non-interactive authentication failure does not start login');
like($warning, qr/interactive terminal/, 'non-interactive login requirement is reported');

($result, $warning, $commands) = run_login_case('auth', 1, 0, 'invalid-token');
is($commands, "prompt\n", 'invalid environment token does not trigger ineffective login');
like($warning, qr/environment token/, 'environment token failure is reported');

($result, $warning, $commands) = run_login_case('network', 1, 0, undef);
is($commands, "prompt\n", 'unrelated CLI errors do not trigger login');

done_testing();
