use strict;
use warnings;

my @load_warnings;
BEGIN {
    $^W = 1;
    $ENV{'PERL_URI_XSESCAPE'} = 1;
    $SIG{__WARN__} = sub { push @load_warnings, @_ };
}

use URI::Escape;
use URI::XSEscape;

BEGIN {
    delete $SIG{__WARN__};
}

use Test::More;

## no critic
for my $name (qw(uri_escape uri_escape_utf8 uri_unescape)) {
    my $xsescape_glob
        = do { no strict 'refs'; *{"URI::XSEscape::$name"}{'CODE'} };
    my $escape_glob
        = do { no strict 'refs'; *{"URI::Escape::$name"}{'CODE'} };
    is( "$escape_glob", "$xsescape_glob",
        "Override $name when PERL_URI_XSESCAPE=1" );
}

is_deeply( \@load_warnings, [],
    'No redefine warnings under perl -w when PERL_URI_XSESCAPE=1' );

is( URI::Escape::uri_escape('a b!'), 'a%20b!',
    'overridden uri_escape 1-arg works' );
is( URI::Escape::uri_escape_utf8("\x{43F}!"), '%D0%BF!',
    'overridden uri_escape_utf8 1-arg works' );
is( URI::Escape::uri_unescape('a%20b%21'), 'a b!',
    'overridden uri_unescape 1-arg works' );

is( URI::Escape::uri_escape('a b', 'a-z'), '%61 %62',
    'overridden uri_escape 2-arg delegates to original' );
is( URI::Escape::uri_escape_utf8("\x{43F} a", 'a-z'), "\xD0\xBF %61",
    'overridden uri_escape_utf8 2-arg does not recurse infinitely' );
is_deeply( [ URI::Escape::uri_unescape('%41', '%42') ], [ 'A', 'B' ],
    'overridden uri_unescape list context delegates to original' );

done_testing;
