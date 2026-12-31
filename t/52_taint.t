#!perl -T
use strict;
use warnings;

use Scalar::Util qw(tainted);
use Test::More;
use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

is(${^TAINT}, 1, 'running under taint mode (-T)');

my $t = $ENV{PATH};
my $clean = 'a b';

ok(tainted($t), '$ENV{PATH} is tainted');
ok(!tainted($clean), 'literal string is clean');

# 1. Separate ops
{
    ok(tainted(uri_escape($t)),          'uri_escape(tainted) is tainted');
    ok(!tainted(uri_escape($clean)),     'uri_escape(clean) is clean');
    ok(tainted(uri_escape_utf8($t)),     'uri_escape_utf8(tainted) is tainted');
    ok(!tainted(uri_escape_utf8($clean)), 'uri_escape_utf8(clean) is clean');
    ok(tainted(uri_unescape($t)),        'uri_unescape(tainted) is tainted');
    ok(!tainted(uri_unescape($clean)),   'uri_unescape(clean) is clean');

    ok(tainted(uri_escape($ENV{PATH})),      'uri_escape($ENV{PATH}) directly is tainted');
    ok(tainted(uri_escape_utf8($ENV{PATH})), 'uri_escape_utf8($ENV{PATH}) directly is tainted');
    ok(tainted(uri_unescape($ENV{PATH})),    'uri_unescape($ENV{PATH}) directly is tainted');
}

# 2. Same op reused across tainted and clean values (no sticky taint, no laundering)
for my $case (
    [ 'uri_escape (op)',      sub { uri_escape($_[0]) } ],
    [ 'uri_escape (&)',       sub { &uri_escape($_[0]) } ],
    [ 'uri_escape_utf8 (op)', sub { uri_escape_utf8($_[0]) } ],
    [ 'uri_escape_utf8 (&)',  sub { &uri_escape_utf8($_[0]) } ],
    [ 'uri_unescape (op)',    sub { uri_unescape($_[0]) } ],
    [ 'uri_unescape (&)',     sub { &uri_unescape($_[0]) } ],
) {
    my ($label, $fn) = @$case;
    # clean -> tainted -> clean (laundering check)
    ok(!tainted($fn->($clean)), "$label: initial clean stays clean");
    ok(tainted($fn->($t)),      "$label: tainted after clean stays tainted");
    ok(!tainted($fn->($clean)), "$label: clean after tainted does not leak taint");
    ok(tainted($fn->($t)),      "$label: tainted again stays tainted");
}

# 3. Same op inside a loop and inside a single statement
{
    my @e_loop = map { uri_escape($_) } ($t, $clean, $t, $clean);
    is_deeply([ map { tainted($_) ? 1 : 0 } @e_loop ], [ 1, 0, 1, 0 ],
        'uri_escape in loop tracks taint per iteration');

    my @eu_loop = map { uri_escape_utf8($_) } ($t, $clean, $t, $clean);
    is_deeply([ map { tainted($_) ? 1 : 0 } @eu_loop ], [ 1, 0, 1, 0 ],
        'uri_escape_utf8 in loop tracks taint per iteration');

    my @u_loop = map { uri_unescape($_) } ($t, $clean, $t, $clean);
    is_deeply([ map { tainted($_) ? 1 : 0 } @u_loop ], [ 1, 0, 1, 0 ],
        'uri_unescape in loop tracks taint per iteration');

    my @pair = (uri_escape($t), uri_escape($clean));
    ok(tainted($pair[0]),  'same statement: first (tainted) stays tainted');
    ok(!tainted($pair[1]), 'same statement: second (clean) stays clean');
}

# 4. 2-argument pattern forwarding and list-context uri_unescape
{
    ok(tainted(uri_escape($t, ':')),          'uri_escape(tainted, pat) stays tainted');
    ok(!tainted(uri_escape($clean, ':')),     'uri_escape(clean, pat) stays clean');
    ok(tainted(uri_escape_utf8($t, ':')),     'uri_escape_utf8(tainted, pat) stays tainted');
    ok(!tainted(uri_escape_utf8($clean, ':')), 'uri_escape_utf8(clean, pat) stays clean');

    my @list = uri_unescape($t, $clean);
    ok(tainted($list[0]),  'list uri_unescape preserves taint on tainted element');
    ok(!tainted($list[1]), 'list uri_unescape leaves clean element clean');
}

# 5. Tied scalar returning tainted value (custom op, &-call, 2-arg)
{
    package TieTaint;
    sub TIESCALAR { my ($c, $v) = @_; return bless { v => $v }, $c }
    sub FETCH { return shift->{v} }
    package main;

    tie my $tt, 'TieTaint', $t;
    my $fn_op  = sub { uri_escape($_[0]) };
    my $fn_amp = sub { &uri_escape($_[0]) };

    ok(tainted($fn_op->($tt)),      'tied tainted via custom op stays tainted');
    ok(!tainted($fn_op->($clean)),  '... does not leak taint to next clean call');
    ok(tainted($fn_amp->($tt)),     'tied tainted via &-call stays tainted');
    ok(!tainted($fn_amp->($clean)), '... does not leak taint to next clean call');
    ok(tainted(uri_escape($tt, ':')),      'tied tainted 2-arg uri_escape stays tainted');
    ok(tainted(uri_escape_utf8($tt, ':')), 'tied tainted 2-arg uri_escape_utf8 stays tainted');
}

done_testing;
