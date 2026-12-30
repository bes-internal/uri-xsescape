use strict;
use warnings;

# Fuzzy tests: random strings (embedded NULs, all bytes, '%' sequences,
# upgraded strings) are compared against plain Perl reference
# implementations. Since the result is written straight into an SV, we also
# check lengths, the NUL terminator, and that results stay valid when the
# same op / target is reused many times.
#
# Use FUZZ_ITER to change the number of iterations, FUZZ_SEED for the seed.

use Test::More;
use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

my $iter = $ENV{FUZZ_ITER} || 3000;
my $seed = defined $ENV{FUZZ_SEED} ? $ENV{FUZZ_SEED} : 20260101;
srand($seed);
diag("seed $seed, $iter iterations");

# what is NOT escaped: A-Z a-z 0-9 - _ . ! ~ * ' ( )
sub ref_escape {
    my ($bytes) = @_;
    return join '', map {
        my $c = chr($_);
        $c =~ /^[A-Za-z0-9\-_.!~*'()]\z/ ? $c : sprintf('%%%02X', $_)
    } unpack('C*', $bytes);
}

sub ref_unescape {
    my ($bytes) = @_;
    $bytes =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;
    return $bytes;
}

my @alphabets = (
    [ map { chr } 0 .. 255 ],
    [ split //, "%0123456789abcdefABCDEFgG\0\xff\x80 -_.~!*'()" ],
    [ split //, "%%%4142%\0%00%" ],
    [ 'a' .. 'z' ],
);

sub random_bytes {
    my $alpha = $alphabets[ int(rand(@alphabets)) ];
    my $max = (0, 1, 2, 3, 7, 8, 15, 16, 17, 63, 64, 65, 200)[ int(rand(13)) ];
    my $len = int(rand($max + 1));
    return join '', map { $alpha->[ int(rand(@$alpha)) ] } 1 .. $len;
}

# every length from 0 to 130, with every single byte
my @cases = map { random_bytes() } 1 .. $iter;
push @cases, map { chr } 0 .. 255;
push @cases, map { 'x' x $_ } 0 .. 130;
push @cases, map { "\0" x $_ } 0 .. 70;
push @cases, '%', '%4', '%41', '%4%', '%%41', "%41\0", "\0%41", '%g1', '%1g', "%\xff\xff";

my $bad = 0;
my $count = 0;
sub check {
    my ($got, $want, $what, $input, $flagged) = @_;
    ++$count;
    return 1 if defined $got && $got eq $want
        && length($got) == length($want)
        && ($flagged || !utf8::is_utf8($got))
        # whatever follows the string is not part of it
        && ($got . "\0X") eq ($want . "\0X");
    return 1 if $bad++ > 10;
    my $show = unpack('H*', $input);
    diag("$what: input hex $show");
    diag("  got:  " . (defined $got ? unpack('H*', $got) : 'undef'));
    diag("  want: " . unpack('H*', $want));
    return 0;
}

my $ok = 1;
foreach my $input (@cases) {
    my $want_e = ref_escape($input);
    my $want_u = ref_unescape($input);

    # single scalar argument: compiled to the custom op
    $ok &= check(uri_escape($input), $want_e, 'uri_escape', $input);
    $ok &= check(uri_unescape($input), $want_u, 'uri_unescape', $input);
    $ok &= check(uri_escape_utf8($input), ref_escape(utf8_of($input)), 'uri_escape_utf8', $input);

    # same, but going through the plain XS sub
    my $e = \&URI::XSEscape::uri_escape;
    my $u = \&URI::XSEscape::uri_unescape;
    $ok &= check($e->($input), $want_e, 'uri_escape (call)', $input);
    $ok &= check($u->($input), $want_u, 'uri_unescape (call)', $input);
    $ok &= check(&uri_escape($input), $want_e, 'uri_escape (&)', $input);

    # an upgraded string has the same characters
    if ($input !~ /[^\x00-\xff]/) {
        my $up = $input;
        utf8::upgrade($up);
        $ok &= check(uri_escape($up), $want_e, 'uri_escape (upgraded)', $input);
        $ok &= check(uri_unescape($up), $want_u, 'uri_unescape (upgraded)', $input, 1);
        $ok &= check(uri_escape_utf8($up), ref_escape(utf8_of($input)), 'uri_escape_utf8 (upgraded)', $input);
    }
}
ok($ok, "all $count single results match the reference");
is($bad, 0, 'no mismatches');

sub utf8_of {
    my ($s) = @_;
    my $copy = $s;
    utf8::encode($copy);    # as characters, like URI::Escape::uri_escape_utf8
    return $copy;
}

# Strings with characters (not only bytes): same result as URI::Escape
{
    my @chars = ('a', '%', '4', '1', 'D', '0', 'B', 'F', "\0", "\xe9", "\x{442}", "\x{263A}", "\x{1F600}");
    my $same = 1;
    my $n = 0;
    for (1 .. $iter) {
        my $str = join '', map { $chars[ int(rand(@chars)) ] } 1 .. int(rand(14));
        utf8::upgrade($str);
        my $want = ref_unescape($str);
        my $got = uri_unescape($str);
        my $got_call = URI::XSEscape::uri_unescape($str);
        ++$n;
        next if $got eq $want && $got_call eq $want && length($got) == length($want);
        $same = 0;
        diag(sprintf('uri_unescape of characters %vX: got %vX, want %vX', $str, $got, $want));
        last;
    }
    ok($same, "uri_unescape of $n strings with characters");
    is(uri_unescape("\x{43F}\x{440}%20\x{438}%41"), "\x{43F}\x{440} \x{438}A", 'cyrillic');
    is(uri_unescape("\x{43F}%C3%A9"), "\x{43F}\xC3\xA9", 'bytes decoded from a string with characters are characters');
}

# The same op is executed many times and its results kept: they must not be
# affected by later calls (pad targets are reused).
{
    my @in = @cases[ 0 .. 400 ];
    my @e = map { uri_escape($_) } @in;
    my @u = map { uri_unescape($_) } @in;
    my @both = map { (uri_escape($_), uri_unescape($_)) } @in;
    my $same = 1;
    for my $i (0 .. $#in) {
        $same &&= $e[$i] eq ref_escape($in[$i]);
        $same &&= $u[$i] eq ref_unescape($in[$i]);
        $same &&= $both[2 * $i] eq ref_escape($in[$i]);
        $same &&= $both[2 * $i + 1] eq ref_unescape($in[$i]);
    }
    ok($same, 'results kept from map are not clobbered by later calls');

    my @refs;
    for my $s (@in[ 0 .. 50 ]) {
        my $r = uri_escape($s);
        push @refs, \$r;
    }
    my @expect = map { ref_escape($_) } @in[ 0 .. 50 ];
    is_deeply([ map { $$_ } @refs ], \@expect, 'references to results stay valid');
}

# Feeding the result back (COW sharing with the pad target)
{
    my $x = 'a b/c%d' . ("\0" x 3);
    my $want = $x;
    for (1 .. 5) {
        $x = uri_escape($x);
        $want = ref_escape($want);
    }
    is($x, $want, 'escaping its own result 5 times');
    for (1 .. 5) {
        $x = uri_unescape($x);
        $want = ref_unescape($want);
    }
    is($x, $want, 'unescaping its own result 5 times');

    my $y = 'x y';
    my $z = uri_escape(uri_escape(uri_escape($y)));
    is($z, ref_escape(ref_escape(ref_escape($y))), 'nested calls');
}

# recursion: the pad target is per depth
{
    my $rec;
    $rec = sub {
        my ($n, $s) = @_;
        return uri_escape($s) if $n == 0;
        my $inner = $rec->($n - 1, $s);
        return uri_escape($inner) . '|' . uri_escape($s);
    };
    my $want = ref_escape('a b');
    $want = ref_escape($want) . '|' . ref_escape('a b') for 1 .. 3;
    is($rec->(3, 'a b'), $want, 'recursion');
}

# Things the call checker must leave alone
{
    my @one = ('a b');
    my @three = ('a b', 'c d', 'e f');
    is(scalar(uri_escape(@one)), 'a%20b', 'array with one element');
    ok(!eval { uri_escape(@three); 1 }, 'array with three elements: too many arguments');
    like($@, qr/too many arguments/, '... says so');
    is(uri_escape('a b', undef), 'a%20b', 'undef pattern');
    is(uri_escape(undef), undef, 'undef');
    is(uri_unescape(undef), undef, 'undef');
    is(uri_escape(''), '', 'empty');
    is(uri_unescape(''), '', 'empty');
    is(uri_escape(0), '0', 'zero');
    is(uri_escape(12.5), '12.5', 'number');
    is(uri_unescape(12), '12', 'number');

    my @list = uri_unescape('%41%42');
    is_deeply(\@list, ['AB'], 'one argument in list context');
    @list = uri_unescape('%41', '%42');
    is_deeply(\@list, ['A', 'B'], 'several arguments in list context');
    my %h = (k => uri_unescape('%41'));
    is($h{k}, 'A', 'in list assignment');

    my %hash = (key => 'a b');
    my @arr = ('c d');
    is(uri_escape($hash{key}), 'a%20b', 'hash element');
    is(uri_escape($arr[0]), 'c%20d', 'array element');
    is(uri_escape("x $hash{key} y"), 'x%20a%20b%20y', 'interpolation');
    is(uri_escape($hash{nokey}), undef, 'missing hash element');
    ok(!exists $hash{nokey}, '... and it is not created');
}

# Magic is called exactly once
{
    package Counter;
    sub TIESCALAR { my ($c, $v) = @_; return bless { v => $v, n => 0 }, $c }
    sub FETCH { my $s = shift; $s->{n}++; return $s->{v} }
    sub STORE { }
    package main;

    tie my $t, 'Counter', 'a b';
    is(uri_escape($t), 'a%20b', 'tied scalar');
    is(tied($t)->{n}, 1, '... fetched once');
    is(uri_unescape($t), 'a b', 'tied scalar');
    is(tied($t)->{n}, 2, '... fetched once more');
    is(&uri_escape($t), 'a%20b', 'tied scalar, plain call');
    is(tied($t)->{n}, 3, '... fetched once more');
}

# Wide characters
{
    my $wide = "abc\x{12C}";
    ok(!eval { uri_escape($wide); 1 }, 'wide character croaks');
    like($@, qr/^Can't escape \\x\{012C\}, try uri_escape_utf8\(\) instead/, '... with the right message');
    is(uri_escape_utf8("\x{263A}\0 "), '%E2%98%BA%00%20', 'uri_escape_utf8 with wide character');
    is(uri_escape_utf8("\xe9"), '%C3%A9', 'uri_escape_utf8 with latin1 byte');
    my $a = "\xe9";
    utf8::upgrade($a);
    is(uri_escape_utf8($a), '%C3%A9', 'uri_escape_utf8 with upgraded latin1 byte');
    is(uri_escape($a), '%E9', 'uri_escape with upgraded latin1 byte');
}

# Errors
{
    ok(!eval { uri_escape([]); 1 }, 'reference croaks');
    like($@, qr/must be a string or number/, '... says so');
    ok(!eval { uri_unescape({}); 1 }, 'reference croaks');
    ok(!eval { uri_escape('a', 'b', 'c'); 1 }, 'too many arguments');
    ok(!eval { uri_escape(undef, 'a', 'b'); 1 }, 'too many arguments even with undef first arg');
    like($@, qr/uri_escape called with too many arguments/, '... says so');
    ok(!eval { uri_escape_utf8(undef, 'a', 'b'); 1 }, 'uri_escape_utf8 too many arguments even with undef first arg');
    like($@, qr/uri_escape_utf8 called with too many arguments/, '... says so');
}

# Magical pattern argument, malformed UTF-8, and stack growth during FETCH
{
    package PatTie;
    sub TIESCALAR { my ($c, $v) = @_; return bless { v => $v }, $c }
    sub FETCH { return shift->{v} }

    package GrowStack;
    sub TIESCALAR { return bless { n => 100 }, shift }
    sub consume { return scalar @_ }
    sub FETCH {
        my $s = shift;
        $s->{n} = $s->{n} < 20000 ? $s->{n} * 2 : 20000;
        my @a = (1) x $s->{n};
        consume(@a);
        return 'a b';
    }
    package main;

    tie my $pat, 'PatTie', 'a-z';
    is(uri_escape('abc', $pat), '%61%62%63', 'tied pattern argument to uri_escape');
    is(uri_escape_utf8('abc', $pat), '%61%62%63', 'tied pattern argument to uri_escape_utf8');
    tie my $up, 'PatTie', undef;
    is(uri_escape('a b', $up), 'a%20b', 'tied undef pattern to uri_escape');
    is(uri_escape_utf8('a b', $up), 'a%20b', 'tied undef pattern to uri_escape_utf8');

    {
        require Encode;
        my $bad = "\xFF\xFE";
        Encode::_utf8_on($bad);
        no warnings 'utf8';
        local $SIG{ALRM} = sub { die "TIMEOUT\n" };
        alarm 2;
        my $ok = eval { uri_escape($bad); 1 };
        my $err = $@;
        alarm 0;
        ok(!$ok, 'malformed UTF-8 in uri_escape croaks without hanging');
        unlike($err, qr/^TIMEOUT/, '... did not hang');
        like($err, qr/Can't escape/, '... croaked with expected message');
    }

    tie my $grow, 'GrowStack';
    my $ok = 1;
    for my $i (1 .. 10) {
        my $r1 = "pre$i:" . uri_escape($grow);
        my $r2 = "pre$i:" . &uri_escape($grow);
        $ok &&= $r1 eq "pre$i:a%20b" && $r2 eq "pre$i:a%20b";
    }
    ok($ok, 'stack activity inside FETCH does not corrupt result');
}

# Long strings, also bigger than any stack buffer
{
    foreach my $n (1000, 4096, 65536, 1_000_000) {
        my $s = join '', map { chr(($_ * 7) % 256) } 1 .. $n;
        my $e = uri_escape($s);
        is($e, ref_escape($s), "long string of $n bytes");
        is(uri_unescape($e), $s, "... and back");
    }
}

done_testing;
