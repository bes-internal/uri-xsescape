use strict;
use warnings;

use Test::More;
use URI::Escape::XS;
use URI::XSEscape;

exit main(@ARGV);

sub main {
    test_printable();
    test_non_printable();

    done_testing;
    return 0;
}

sub test_printable {
    my @strings = (
        ['empty', ''],
        ['ascii', 'hello'],
        ['punct', 'gonzo & ale'],
        ['sentence', 'I said this: you / them ~ us & me _will_ "do-it" NOW!'],
        ['utf8 bytes', 'http://www.google.co.jp/search?q=小飼弾'],
        ['wide kanji', "http://www.google.co.jp/search?q=\x{5C0F}\x{98FC}\x{5F3E}"],
        ['latin1 byte', "\x{00E9}"],
        ['latin1 upgraded', do { my $s = "\x{00E9}"; utf8::upgrade($s); $s }],
        ['bmp symbol', "\x{263A}"],
        ['emoji', "\x{1F600}"],
    );
    foreach my $case (@strings) {
        my ($label, $string) = @$case;
        my $escaped = URI::XSEscape::uri_escape_utf8($string);
        my $wanted = do { my $b = $string; utf8::encode($b); URI::Escape::XS::encodeURIComponent($b) };
        is($escaped, $wanted,
           "escaping of printable string ($label) works");
    }
}

sub test_non_printable {
    my @strings = (
        [ 10, ],
        [ 10, 13, ],
    );
    foreach my $chars (@strings) {
        my $string = join('', map { chr($_) } @$chars);
        my $show = join(':', map { $_ } @$chars);
        my $escaped = URI::XSEscape::uri_escape_utf8($string);
        my $wanted = do { my $b = $string; utf8::encode($b); URI::Escape::XS::encodeURIComponent($b) };
        is($escaped, $wanted,
           "escaping of non-printable string [$show] works");
    }
}
