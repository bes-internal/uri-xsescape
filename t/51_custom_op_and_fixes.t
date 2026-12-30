use strict;
use warnings;

use B ();
use Config;
use Encode ();
use Scalar::Util qw(dualvar);
use Test::More;
use URI::Escape ();
use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

sub collect_ops {
    my ($coderef) = @_;
    my @ops;
    my $walk;
    $walk = sub {
        my ($op) = @_;
        return if !$op || ref($op) eq 'B::NULL';
        push @ops, $op->name;
        if ($op->flags & B::OPf_KIDS) {
            for (my $kid = $op->first; $kid && ref($kid) ne 'B::NULL'; $kid = $kid->sibling) {
                $walk->($kid);
            }
        }
    };
    $walk->(B::svref_2object($coderef)->ROOT);
    return { map { $_ => 1 } @ops };
}

# 1. Custom op compilation vs fallback to entersub
{
    my $x = 'a b';
    my $p = 'a-z';
    my @a = ('a b');
    sub helper_val { return 'a b' }

    for my $case (
        [ 'uri_escape',      sub { uri_escape($x) } ],
        [ 'uri_escape_utf8', sub { uri_escape_utf8($x) } ],
        [ 'uri_unescape',    sub { uri_unescape($x) } ],
    ) {
        my ($name, $code) = @$case;
        my $ops = collect_ops($code);
        ok($ops->{$name}, "$name(\$x) compiles to custom op $name");
        ok(!$ops->{entersub}, "... with no entersub");
    }

    for my $case (
        [ '&uri_escape($x)',       sub { &uri_escape($x) } ],
        [ 'uri_escape($x, $p)',    sub { uri_escape($x, $p) } ],
        [ 'uri_escape(@a)',        sub { uri_escape(@a) } ],
        [ 'uri_escape(helper())',  sub { uri_escape(helper_val()) } ],
    ) {
        my ($label, $code) = @$case;
        my $ops = collect_ops($code);
        ok($ops->{entersub}, "$label falls back to entersub");
        ok(!$ops->{uri_escape}, "... with no uri_escape custom op");
    }
}

# 2. All 12 whitelisted scalar ops compile to the custom op and return exact values
{
    my $pad = 'a b';
    our $pkg = 'c d';
    my @arr = ('e f');
    my %hash = (k => 'g h');
    my $p1 = 'i ';
    my $p2 = 'j';
    my @parts = ('k', 'l');
    my $fmt = '%s %s';
    my $src = 'xxm nyy';
    my $up  = 'O P';
    my $lo  = 'q r';

    my @scalar_cases = (
        [ 'CONST',     sub { uri_escape('a b') },           'a%20b' ],
        [ 'PADSV',     sub { uri_escape($pad) },            'a%20b' ],
        [ 'RV2SV',     sub { uri_escape($pkg) },            'c%20d' ],
        [ 'AELEM',     sub { uri_escape($arr[0]) },         'e%20f' ],
        [ 'HELEM',     sub { uri_escape($hash{k}) },        'g%20h' ],
        [ 'CONCAT',    sub { uri_escape($p1 . $p2) },       'i%20j' ],
        [ 'STRINGIFY', sub { uri_escape("$pad") },          'a%20b' ],
        [ 'JOIN',      sub { uri_escape(join(' ', @parts)) }, 'k%20l' ],
        [ 'SPRINTF',   sub { uri_escape(sprintf($fmt, 'a', 'b')) }, 'a%20b' ],
        [ 'SUBSTR',    sub { uri_escape(substr($src, 2, 3)) }, 'm%20n' ],
        [ 'LC',        sub { uri_escape(lc($up)) },         'o%20p' ],
        [ 'UC',        sub { uri_escape(uc($lo)) },         'Q%20R' ],
    );
    for my $case (@scalar_cases) {
        my ($opname, $code, $want) = @$case;
        my $ops = collect_ops($code);
        ok($ops->{uri_escape}, "$opname compiles to custom op uri_escape");
        is($code->(), $want, "$opname returns expected value");
    }

    is(uri_escape_utf8(uc("\x{43f} ")), '%D0%9F%20', 'uri_escape_utf8 custom op with UC');
    is(uri_unescape(lc('A%20%2F')), 'a /', 'uri_unescape custom op with LC');
}

# 3. TARG / SV edge cases
{
    my @ook;
    for my $s ('a b', 'c d') {
        for (uri_escape($s)) {
            s/^a//;
            push @ook, $_;
        }
    }
    is_deeply(\@ook, ['%20b', 'c%20d'], 'SvOOK on TARG does not corrupt subsequent calls');

    my @rok;
    for my $s ('a b', 'c d') {
        for (uri_escape($s)) {
            push @rok, $_;
            $_ = [1, 2];
        }
    }
    is_deeply(\@rok, ['a%20b', 'c%20d'], 'SvROK on TARG does not corrupt subsequent calls');

    my @refs = map { \uri_escape($_) } ('a b', 'c d');
    is_deeply([ map { $$_ } @refs ], ['a%20b', 'c%20d'], '\uri_escape($_) keeps distinct refs');

    # Error recovery on the same custom op
    my $call_e = sub { return uri_escape($_[0]) };
    ok(!eval { $call_e->("x\x{12C}"); 1 }, 'wide char croaks in custom op');
    is($call_e->('a b'), 'a%20b', '... custom op works cleanly afterwards');
    ok(!eval { $call_e->([]); 1 }, 'reference croaks in custom op');
    is($call_e->('c d'), 'c%20d', '... custom op works cleanly afterwards');

    # Void context still croaks
    ok(!eval { uri_escape("x\x{12C}"); 1 }, 'wide char croaks in void context');
}

# 4. Decoding table & UTF-8 preservation
{
    my @seqs = ('%', 'a%', '%2', 'a%2', '%2g', '%g2', '%GG', "%\0a", "%a\0", '%%41', '%2f%2F%aB%Ab');
    for my $s (@seqs) {
        my $got = uri_unescape($s);
        my $want = URI::Escape::uri_unescape($s);
        is($got, $want, 'uri_unescape bytes matches URI::Escape for ' . unpack('H*', $s));
        ok(!utf8::is_utf8($got), '... result is byte string');

        my $u = $s;
        utf8::upgrade($u);
        my $got_u = uri_unescape($u);
        my $want_u = URI::Escape::uri_unescape($u);
        is($got_u, $want_u, 'uri_unescape upgraded matches URI::Escape for ' . unpack('H*', $s));
        ok(utf8::is_utf8($got_u), '... result keeps UTF-8 flag');
    }

    my $ascii_up = '%41';
    utf8::upgrade($ascii_up);
    my $ascii_got = uri_unescape($ascii_up);
    is($ascii_got, 'A', 'upgraded ASCII %41 decodes to A');
    ok(utf8::is_utf8($ascii_got), '... and keeps UTF-8 flag');

    my $mixed = "\x{43F}%80%E9%FF";
    my $mixed_got = uri_unescape($mixed);
    is($mixed_got, "\x{43F}\x{80}\x{E9}\x{FF}", 'decoded high bytes in UTF-8 string become characters');
    ok(utf8::is_utf8($mixed_got), '... UTF-8 flag preserved');
    is(length($mixed_got), 4, '... length is 4 characters');
    is($mixed_got, URI::Escape::uri_unescape($mixed), '... matches URI::Escape');

    is(scalar uri_unescape('%41', '%42'), 'A', 'multi-arg uri_unescape in scalar context');
    {
        local $SIG{__WARN__} = sub {};
        is_deeply([ uri_unescape(undef, '%42') ], [ undef, 'B' ], 'multi-arg uri_unescape list context with undef');
    }
}

# 5. Regression tests for fixed bugs
{
    # Malformed UTF-8 in bytes_of: must not loop or read past start of buffer
    my @malformed = (
        [ 'FF FE',      "\xFF\xFE",         qr/Can't escape/ ],
        [ 'C0 AF',      "\xC0\xAF",         qr/Can't escape/ ],
        [ 'E0 80',      "\xE0\x80",         qr/Can't escape/ ],
        [ 'FF + U+012C', "\xFF\xC4\xAC",    qr/^Can't escape \\x\{012C\}, try uri_escape_utf8\(\) instead/ ],
    );
    for my $case (@malformed) {
        my ($label, $raw, $pat) = @$case;
        my $bad = $raw;
        Encode::_utf8_on($bad);
        no warnings 'utf8';
        local $SIG{ALRM} = sub { die "TIMEOUT\n" };
        alarm 2;
        my $ok = eval { uri_escape($bad); 1 };
        my $err = $@;
        alarm 0;
        ok(!$ok, "malformed UTF-8 ($label) croaks");
        unlike($err, qr/^TIMEOUT/, "... without hanging");
        like($err, $pat, "... with expected error");
    }

    # Tied / magical pattern arguments (including regex capture $1)
    package MagicPat;
    sub TIESCALAR { my ($c, $v) = @_; return bless { v => $v, n => 0 }, $c }
    sub FETCH { my $s = shift; $s->{n}++; return $s->{v} }
    package main;

    tie my $pat_str, 'MagicPat', 'a-z';
    tie my $pat_re,  'MagicPat', qr/[bc]/;
    tie my $pat_emp, 'MagicPat', '';
    tie my $pat_und, 'MagicPat', undef;

    is(uri_escape('abc', $pat_str), '%61%62%63', 'tied string pattern for uri_escape');
    is(uri_escape_utf8('abc', $pat_str), '%61%62%63', 'tied string pattern for uri_escape_utf8');
    is(uri_escape('abcd', $pat_re), 'a%62%63d', 'tied qr// pattern for uri_escape');
    ok(!eval { uri_escape('a b', $pat_emp); 1 }, 'tied empty string pattern delegates to URI::Escape');
    like($@, qr/Unmatched \[ in regex/, '... which rejects empty character class');
    is(uri_escape('a b', $pat_und), 'a%20b', 'tied undef pattern for uri_escape');
    is(uri_escape_utf8('a b', $pat_und), 'a%20b', 'tied undef pattern for uri_escape_utf8');

    'xbc' =~ /(bc)/;
    is(uri_escape('abcd', $1), 'a%62%63d', 'regex capture $1 magic pattern for uri_escape');
    is(uri_escape_utf8('abcd', $1), 'a%62%63d', 'regex capture $1 magic pattern for uri_escape_utf8');

    # Arity check must happen before SvGETMAGIC on first arg
    tie my $t_undef, 'MagicPat', undef;
    ok(!eval { uri_escape($t_undef, 'a', 'b'); 1 }, 'uri_escape 3 args with tied undef croaks');
    like($@, qr/uri_escape called with too many arguments/, '... says so');
    is(tied($t_undef)->{n}, 0, '... without calling FETCH');

    ok(!eval { uri_escape_utf8($t_undef, 'a', 'b'); 1 }, 'uri_escape_utf8 3 args with tied undef croaks');
    like($@, qr/uri_escape_utf8 called with too many arguments/, '... says so');
    is(tied($t_undef)->{n}, 0, '... without calling FETCH');

    # Tied first arg to uri_escape_utf8 is fetched once
    tie my $t_utf8, 'MagicPat', "\x{43F} ";
    is(uri_escape_utf8($t_utf8), '%D0%BF%20', 'uri_escape_utf8 tied scalar (custom op)');
    is(tied($t_utf8)->{n}, 1, '... fetched once');
    is(&uri_escape_utf8($t_utf8), '%D0%BF%20', 'uri_escape_utf8 tied scalar (&-call)');
    is(tied($t_utf8)->{n}, 2, '... fetched once more');

    # 2-arg forwarding fetches both tied arguments exactly once
    tie my $t_s1, 'MagicPat', 'abc';
    tie my $t_p1, 'MagicPat', 'a-z';
    is(uri_escape($t_s1, $t_p1), '%61%62%63', '2-arg uri_escape with tied string and pattern');
    is(tied($t_s1)->{n}, 1, '... first arg fetched once');
    is(tied($t_p1)->{n}, 1, '... pattern arg fetched once');

    tie my $t_s2, 'MagicPat', "\x{43F} a";
    tie my $t_p2, 'MagicPat', 'a-z';
    is(uri_escape_utf8($t_s2, $t_p2), "\xD0\xBF %61", '2-arg uri_escape_utf8 with tied string and pattern');
    is(tied($t_s2)->{n}, 1, '... first arg fetched once');
    is(tied($t_p2)->{n}, 1, '... pattern arg fetched once');

    # 0-arg and empty-array calls match URI::Escape and 0.002000
    my @empty = ();
    is(uri_escape(),               undef, '0-arg uri_escape returns undef');
    is(uri_escape_utf8(),          undef, '0-arg uri_escape_utf8 returns undef');
    is(uri_unescape(),             undef, '0-arg uri_unescape returns undef');
    is(uri_escape(@empty),         undef, 'empty-array uri_escape returns undef');
    is(uri_escape_utf8(@empty),    undef, 'empty-array uri_escape_utf8 returns undef');
    is(scalar uri_unescape(@empty), undef, 'empty-array scalar uri_unescape returns undef');
    is_deeply([ uri_unescape(@empty) ], [ undef ], 'empty-array list uri_unescape returns (undef)');

    # Exotic and read-only SVs
    my $vs = v65.32.66;
    is(uri_escape($vs), 'A%20B', 'v-string escaped');

    my $dv = dualvar(42, 'a b');
    is(uri_escape($dv), 'a%20b', 'dualvar uses string slot');

    my $ro_upg = "a\xe9";
    utf8::upgrade($ro_upg);
    Internals::SvREADONLY($ro_upg, 1);
    is(uri_escape($ro_upg), 'a%E9', 'read-only upgraded Latin-1 uri_escape');
    is(uri_escape_utf8($ro_upg), 'a%C3%A9', 'read-only upgraded Latin-1 uri_escape_utf8');
    is(uri_unescape($ro_upg), "a\xe9", 'read-only upgraded Latin-1 uri_unescape');

    my $ro_lat1 = "a\xe9";
    Internals::SvREADONLY($ro_lat1, 1);
    is(uri_escape_utf8($ro_lat1), 'a%C3%A9', 'read-only raw Latin-1 uri_escape_utf8');
    ok(!utf8::is_utf8($ro_lat1), '... does not mutate SvUTF8 flag');

    my $ro_num = 42;
    Internals::SvREADONLY($ro_num, 1);
    is(uri_escape($ro_num), '42', 'read-only number uri_escape');
    is(uri_escape_utf8($ro_num), '42', 'read-only number uri_escape_utf8');
    is(uri_unescape($ro_num), '42', 'read-only number uri_unescape');
}

# 6. ithreads safety
SKIP: {
    skip 'Perl built without ithreads', 1 unless $Config{useithreads};
    require threads;
    my @threads = map {
        my $id = $_;
        threads->create(sub {
            for my $i (1 .. 100) {
                my $s = "a b/$id-$i!\x{e9}";
                my $e = uri_escape($s);
                return "escape:$e" if uri_unescape($e) ne $s;
                return "amp" if &uri_unescape(&uri_escape($s)) ne $s;
                my $eu = uri_escape_utf8("q=\x{43F}\x{440}$id:$i");
                return "utf8:$eu" unless $eu =~ /^q%3D%D0%BF%D1%80/;
                my $ep = uri_escape('abc', 'a-z');
                return "pat:$ep" if $ep ne '%61%62%63';
            }
            return 'ok';
        });
    } 1 .. 4;
    is_deeply([ map { $_->join } @threads ], [ ('ok') x 4 ], 'ithreads concurrent calls succeed');
}

done_testing;
