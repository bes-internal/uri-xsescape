use strict;
use warnings;

use Encode ();
use Test::More;
use URI::Escape ();
use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

my $has_xs = eval { require URI::Escape::XS; 1 };

sub ref_escape {
    my ($bytes) = @_;
    return join '', map {
        my $c = chr($_);
        $c =~ /^[A-Za-z0-9\-_.!~*'()]\z/ ? $c : sprintf('%%%02X', $_)
    } unpack('C*', $bytes);
}

# 1. Exhaustive 256-byte (0x00..0xFF) checks for all 3 functions
{
    my $all_bytes = join '', map { chr($_) } 0 .. 255;
    my $all_upg   = $all_bytes;
    utf8::upgrade($all_upg);

    my $want_e = ref_escape($all_bytes);
    my $all_u8 = $all_bytes;
    utf8::encode($all_u8);
    my $want_eu = ref_escape($all_u8);

    my $e_ok = 1;
    my $eu_ok = 1;
    my $u_ok = 1;
    for my $b (0 .. 255) {
        my $raw = chr($b);
        my $upg = $raw;
        utf8::upgrade($upg);

        my $exp_e = ref_escape($raw);
        my $got_e = uri_escape($raw);
        my $got_e_upg = uri_escape($upg);
        $e_ok &&= $got_e eq $exp_e && $got_e_upg eq $exp_e
            && !utf8::is_utf8($got_e) && !utf8::is_utf8($got_e_upg);
        if ($has_xs) {
            $e_ok &&= $got_e eq URI::Escape::XS::encodeURIComponent($raw);
        }

        my $raw_u8 = $raw;
        utf8::encode($raw_u8);
        my $exp_eu = ref_escape($raw_u8);
        my $got_eu = uri_escape_utf8($raw);
        my $got_eu_upg = uri_escape_utf8($upg);
        $eu_ok &&= $got_eu eq $exp_eu && $got_eu_upg eq $exp_eu
            && !utf8::is_utf8($got_eu) && !utf8::is_utf8($got_eu_upg);
        $eu_ok &&= !utf8::is_utf8($raw); # must not mutate input

        my $hi = sprintf('%%%02X', $b);
        my $lo = sprintf('%%%02x', $b);
        my $hi_upg = $hi;
        my $lo_upg = $lo;
        utf8::upgrade($hi_upg);
        utf8::upgrade($lo_upg);
        my $got_u_hi = uri_unescape($hi);
        my $got_u_lo = uri_unescape($lo);
        my $got_u_hi_u = uri_unescape($hi_upg);
        my $got_u_lo_u = uri_unescape($lo_upg);
        $u_ok &&= $got_u_hi eq $raw && $got_u_lo eq $raw
            && !utf8::is_utf8($got_u_hi) && !utf8::is_utf8($got_u_lo)
            && $got_u_hi_u eq $upg && $got_u_lo_u eq $upg
            && utf8::is_utf8($got_u_hi_u) && utf8::is_utf8($got_u_lo_u)
            && length($got_u_hi_u) == 1 && length($got_u_lo_u) == 1;
    }

    ok($e_ok,  'all 256 single bytes match reference for uri_escape (raw & upgraded)');
    ok($eu_ok, 'all 256 single bytes match reference for uri_escape_utf8 (raw & upgraded)');
    ok($u_ok,  'all 256 %XX/%xx sequences decode properly (raw & upgraded)');

    is(uri_escape($all_bytes), $want_e, '256-byte string uri_escape');
    is(uri_escape($all_upg),   $want_e, '256-byte upgraded string uri_escape');
    is(uri_escape_utf8($all_bytes), $want_eu, '256-byte raw Latin-1 string uri_escape_utf8');
    is(uri_escape_utf8($all_upg),   $want_eu, '256-byte upgraded string uri_escape_utf8');
    is(uri_unescape($want_e), $all_bytes, 'round-trip uri_unescape(uri_escape(0..255))');
    is(uri_unescape($want_eu), $all_u8, 'round-trip uri_unescape(uri_escape_utf8(0..255))');
}

# 2. Surrogates, non-characters, and above-Unicode code points
{
    no warnings 'utf8';
    for my $cp (0xD800, 0xDFFF, 0xFDD0, 0xFFFF, 0x10FFFF, 0x110000, 0x7FFFFFFF) {
        my $s = chr($cp);
        my $hex = sprintf('%04X', $cp);
        ok(!eval { uri_escape($s); 1 }, "uri_escape(U+$hex) croaks");
        like($@, qr/^Can't escape \\x\{\Q$hex\E\}, try uri_escape_utf8\(\) instead/,
            "... reports U+$hex");

        my $got_eu = uri_escape_utf8($s);
        my $want_eu = URI::Escape::uri_escape_utf8($s);
        is($got_eu, $want_eu, "uri_escape_utf8(U+$hex) matches URI::Escape");
        ok(!utf8::is_utf8($got_eu), "... returns bytes");

        my $in = $s . '%20%E9';
        my $got_u = uri_unescape($in);
        my $want_u = URI::Escape::uri_unescape($in);
        is($got_u, $want_u, "uri_unescape(U+$hex...) matches URI::Escape");
        ok(utf8::is_utf8($got_u), "... preserves UTF-8 flag");
    }
}

# 3. Malformed UTF-8 across all 3 functions
{
    no warnings 'utf8';
    for my $case (
        [ 'FF FE',    "\xFF\xFE" ],
        [ 'C0 80',    "\xC0\x80" ],
        [ 'C2',       "\xC2" ],
        [ 'E0 A0',    "\xE0\xA0" ],
        [ 'F0 90 80', "\xF0\x90\x80" ],
        [ '80',       "\x80" ],
    ) {
        my ($label, $raw) = @$case;
        my $bad = $raw;
        Encode::_utf8_on($bad);

        local $SIG{ALRM} = sub { die "TIMEOUT\n" };
        alarm 2;
        my $ok = eval { uri_escape($bad); 1 };
        my $err = $@;
        alarm 0;
        ok(!$ok, "uri_escape malformed ($label) croaks");
        unlike($err, qr/^TIMEOUT/, '... does not hang');

        alarm 2;
        my $eu = eval { uri_escape_utf8($bad) };
        my $eu_err = $@;
        alarm 0;
        is($eu_err, '', "uri_escape_utf8 malformed ($label) does not die or hang");
        is($eu, ref_escape($raw), "... escapes raw bytes in uppercase hex");

        alarm 2;
        my $u = eval { uri_unescape($bad) };
        my $u_err = $@;
        alarm 0;
        is($u_err, '', "uri_unescape malformed ($label) does not die or hang");
        ok(utf8::is_utf8($u), '... preserves UTF-8 flag');
    }
}

# 4. Embedded NUL bytes
{
    is(uri_escape("\0"), '%00', 'uri_escape single NUL');
    is(uri_escape_utf8("\0\xe9\0"), '%00%C3%A9%00', 'uri_escape_utf8 with embedded NULs');
    my $u0 = uri_unescape('%00');
    is($u0, "\0", 'uri_unescape %00');
    is(length($u0), 1, '... length is 1');
    ok(!eval { uri_escape("\0\x{012C}"); 1 }, 'uri_escape does not stop scanning at NUL');
    like($@, qr/^Can't escape \\x\{012C\}/, '... reports U+012C after NUL');
    is(uri_escape("a\0b", "\0"), 'a%00b', '2-arg uri_escape with NUL pattern');
    is(uri_unescape("\0%00\0"), "\0\0\0", 'uri_unescape byte string with embedded NULs');
    my $nu = "\0%00\0";
    utf8::upgrade($nu);
    my $nu_got = uri_unescape($nu);
    is($nu_got, "\0\0\0", 'uri_unescape upgraded string with embedded NULs');
    ok(utf8::is_utf8($nu_got), '... preserves UTF-8 flag');
}

# 5. Exotic SVs, contexts, and error paths
{
    # Shared hash keys (HEK COW)
    my %h = ('a b' => 1, "a\xe9" => 2, "\x{43f}!" => 3);
    my %got_eu = map { $_ => uri_escape_utf8($_) } keys %h;
    is($got_eu{'a b'},      'a%20b',     'shared hash key (ASCII) uri_escape_utf8');
    is($got_eu{"a\xe9"},    'a%C3%A9',   'shared hash key (Latin-1) uri_escape_utf8');
    is($got_eu{"\x{43f}!"}, '%D0%BF!',   'shared hash key (UTF-8) uri_escape_utf8');
    is(uri_unescape((grep { $_ eq 'a b' } keys %h)[0]), 'a b', 'shared hash key uri_unescape');

    # Typeglob
    is(uri_escape(*STDOUT), '*main%3A%3ASTDOUT', 'typeglob uri_escape');

    # substr lvalue
    my $s = 'xx a b yy';
    for (substr($s, 3, 3)) {
        is(uri_escape($_),      'a%20b', 'substr lvalue uri_escape');
        is(uri_escape_utf8($_), 'a%20b', 'substr lvalue uri_escape_utf8');
    }

    # Regex match variables ($1, $&) in custom op path
    'foo a b bar' =~ /(a b)/;
    is(uri_escape($1),      'a%20b', '$1 custom op uri_escape');
    is(uri_escape_utf8($1), 'a%20b', '$1 custom op uri_escape_utf8');
    is(uri_escape($&),      'a%20b', '$& custom op uri_escape');
    'foo %41%20 bar' =~ /(%41%20)/;
    is(uri_unescape($1),    'A ',    '$1 custom op uri_unescape');
    is(uri_unescape($&),    'A ',    '$& custom op uri_unescape');

    # sort callback
    my @sorted = sort { uri_escape($a) cmp uri_escape($b) } ('c d', 'a b', 'b c');
    is_deeply(\@sorted, ['a b', 'b c', 'c d'], 'works inside sort block');

    # builtin booleans (Perl 5.36+)
    if ($] >= 5.036) {
        require builtin;
        no warnings 'experimental::builtin';
        is(uri_escape(builtin::true()),  '1', 'builtin::true() escapes as 1');
        is(uri_escape(builtin::false()), '',  'builtin::false() escapes as empty');
    }

    # Re-entrant FETCH calling URI::XSEscape recursively
    package ReentrantTie;
    sub TIESCALAR { my ($c, $v) = @_; return bless { v => $v }, $c }
    sub FETCH {
        my $v = shift->{v};
        return URI::XSEscape::uri_unescape(URI::XSEscape::uri_escape_utf8($v));
    }
    package main;
    tie my $rt, 'ReentrantTie', 'a b/c';
    is(uri_escape($rt), 'a%20b%2Fc', 're-entrant FETCH works cleanly');

    # undef first arg with invalid regex pattern returns undef without compiling regex
    is(uri_escape(undef, 'd-c'),      undef, 'uri_escape(undef, invalid range) returns undef');
    is(uri_escape_utf8(undef, 'd-c'), undef, 'uri_escape_utf8(undef, invalid range) returns undef');

    # Reference error for uri_escape_utf8 (custom op and &-call)
    ok(!eval { uri_escape_utf8([]); 1 }, 'uri_escape_utf8([]) croaks (custom op)');
    like($@, qr/^uri_escape_utf8's mandatory first argument must be a string or number/, '... says so');
    ok(!eval { &uri_escape_utf8([]); 1 }, 'uri_escape_utf8([]) croaks (&-call)');
    like($@, qr/^uri_escape_utf8's mandatory first argument must be a string or number/, '... says so');

    # Void context reference error for uri_unescape
    ok(!eval { uri_unescape({}); 1 }, 'uri_unescape({}) croaks in void context');

    # Nested calls for uri_escape_utf8 and uri_unescape
    my $n_eu = uri_escape_utf8(uri_escape_utf8("a\xe9"));
    is($n_eu, 'a%25C3%25A9', 'nested uri_escape_utf8');
    is(uri_unescape(uri_unescape($n_eu)), "a\xc3\xa9", 'nested uri_unescape');
}

done_testing;
