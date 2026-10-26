package URI::XSEscape;

# This module is meant to be loaded by short-lived processes (CGI), so it
# is deliberately kept lean: no strict, no warnings, no Exporter, no parent,
# no Carp. The only module loaded is XSLoader; URI::Escape is only loaded
# when something needs it (see _original() below).

use XSLoader;

our $VERSION = '0.002000';
XSLoader::load( 'URI::XSEscape', $VERSION );

our %escapes;
my ($orig_escape, $orig_escape_utf8, $orig_unescape);

# Poor man's Exporter: nothing is exported by default.
sub import {
    my $class = shift;
    my $caller = caller;
    foreach my $name (@_) {
        if ($name eq '%escapes') {
            _original();
            *{"${caller}::escapes"} = \%escapes;
        }
        elsif ($name eq 'uri_escape' || $name eq 'uri_escape_utf8' || $name eq 'uri_unescape') {
            *{"${caller}::$name"} = \&{$name};
        }
        else {
            require Carp;
            Carp::croak(qq{"$name" is not exported by the $class module});
        }
    }
}

# Get hold of the real functions in URI::Escape, before we may replace them.
sub _original {
    return if $orig_escape;
    require URI::Escape;
    $orig_escape      = \&URI::Escape::uri_escape;
    $orig_escape_utf8 = \&URI::Escape::uri_escape_utf8;
    $orig_unescape    = \&URI::Escape::uri_unescape;
    *escapes = \%URI::Escape::escapes;
}

# Called from XS for the cases that are not handled in C.
sub _escape_pattern      { _original(); return $orig_escape->(@_) }
sub _escape_utf8_pattern { _original(); return $orig_escape_utf8->(@_) }
sub _unescape_list       { _original(); return $orig_unescape->(@_) }

# Replace the functions in URI::Escape only if explicitly asked to:
#   PERL_URI_XSESCAPE unset or 0 => no (default)
#   PERL_URI_XSESCAPE=1          => yes
if ($ENV{'PERL_URI_XSESCAPE'}) {
    _original();
    *URI::Escape::uri_escape      = \&uri_escape;
    *URI::Escape::uri_escape_utf8 = \&uri_escape_utf8;
    *URI::Escape::uri_unescape    = \&uri_unescape;
}

1;

__END__

=pod

=encoding utf8

=head1 NAME

URI::XSEscape - Fast XS URI-escaping library, compatible with C<encodeURIComponent> from L<URI::Escape::XS>.

=head1 VERSION

Version 0.002000

=head1 FORK NOTICE

This is a fork of L<https://github.com/gonzus/uri-xsescape>, kept for
backward compatibility with C<encodeURIComponent> from L<URI::Escape::XS>.
Escaping follows RFC 2396 ("mark" characters are left alone), not RFC 3986
as L<URI::Escape> does. If you need the exact output of L<URI::Escape>, use
that module or the upstream distribution instead.

With a single argument, C<uri_escape> and C<uri_escape_utf8> do NOT escape:

    A-Z a-z 0-9 - _ . ! ~ * ' ( )

Everything else is escaped as C<%XX> (upper case hex digits), including:

    space " # $ % & + , / : ; < = > ? @ [ \ ] ^ ` { | } and all bytes >= 0x80

The only difference with L<URI::Escape> is that the latter also escapes
C<! * ' ( )>.

=head1 SYNOPSIS

    use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

    my $escaped   = uri_escape("a b!");        # "a%20b!"
    my $unescaped = uri_unescape($escaped);    # "a b!"

    # or, without importing anything
    my $e = URI::XSEscape::uri_escape("a b!");

=head1 DESCRIPTION

Call the functions of L<URI::XSEscape> directly (or import them) to get
a faster C implementation. With a single argument, C<uri_escape> and
C<uri_escape_utf8> are compatible with C<encodeURIComponent> from
L<URI::Escape::XS>: the characters C<! ' ( ) * - . _ ~> are not escaped.
This differs from L<URI::Escape>, which escapes C<! ' ( ) *>.

By default L<URI::Escape> is left untouched. Only if the environment
variable C<PERL_URI_XSESCAPE> is set to a true value, the methods in
L<URI::Escape> will be overwritten with the ones in this module.

The module is meant for short-lived processes such as CGI: it loads
nothing but L<XSLoader>. L<URI::Escape> is only loaded when it is really
needed, that is, when C<uri_escape> or C<uri_escape_utf8> get a second
argument (a pattern), when C<uri_unescape> is called with several
arguments in list context, or when C<%escapes> is imported. In those cases
the work is delegated to L<URI::Escape>.

=head1 METHODS/ATTRIBUTES

These match the API described in L<URI::Escape>.

Please see those modules for documentation on what these methods and
attributes are.

=head2 uri_escape

=head2 uri_escape_utf8

=head2 uri_unescape

=head1 BENCHMARKS

Measured with C<tools/bench.pl> (set C<BENCH_COUNT=-2> to run each case for 2
CPU seconds), Perl 5.36.0 on Linux (WSL2), L<URI::Escape> 5.19 and
L<URI::Escape::XS> 0.14. Absolute numbers change from one run and one machine to
another; compare the ratios between rows of the same run.

For the common cases, which are calling C<uri_escape> or C<uri_unescape> with a
single argument, this fork runs more than 80 times faster than
L<URI::Escape> and 5 to 7 times faster than L<URI::Escape::XS>. C<uri_escape_utf8> runs
about 36 times faster than L<URI::Escape> (there is no L<URI::Escape::XS>
equivalent to compare with). With a second argument
(a pattern), the work is delegated to L<URI::Escape>, so there is no gain, and it
is a little slower because of the extra call.

Compared to the upstream distribution
(L<https://github.com/gonzus/uri-xsescape> at commit e34e9db, run with
C<PERL_URI_XSESCAPE=0>), same machine, same benchmark, in calls per second:

    case                 upstream      this fork   this fork / upstream
    uri_escape          1,678,356      8,989,338                   5.4x
    uri_escape_utf8     2,075,799      3,058,342                   1.5x
    uri_unescape        2,272,120     14,369,594                   6.3x
    uri_escape_in         172,804        155,152                   0.9x
    uri_escape_not_in      85,432         78,672                   0.9x

What makes the difference: no Perl wrapper around the XS functions, the result
is written straight into the result SV with its exact size, and a call with a
single scalar argument (C<uri_escape($x)>, C<uri_escape($h{k})>, ...) is compiled
to one op, without a sub call. Calls through a code reference (C<< $f->($x) >>) or
with an array argument are normal calls and were 15% to 35% slower than that in my measurements.
The two last rows are within the noise of the benchmark (both delegate to
L<URI::Escape>).

Note that C<uri_escape> here follows C<encodeURIComponent> and does not escape
C<! ' ( ) *>, so it does not return the same string as L<URI::Escape> (it does
return the same as L<URI::Escape::XS>). See the fork notice above.

Full output for upstream (built from commit e34e9db, running C<tools/bench.pl>
of this fork, which accepts C<BENCH_COUNT>):

    $ BENCH_COUNT=-2 PERL_URI_XSESCAPE=0 perl -Iblib/lib -Iblib/arch tools/bench.pl
    URI::Escape 5.19 / URI::Escape::XS 0.14 / URI::XSEscape 0.002000
    -- uri_escape
                         Rate     URI::Escape   URI::XSEscape URI::Escape::XS
    URI::Escape      113328/s              --            -93%            -94%
    URI::XSEscape   1678356/s           1381%              --            -13%
    URI::Escape::XS 1920357/s           1595%             14%              --

    -- uri_escape_in
                        Rate   URI::XSEscape     URI::Escape URI::Escape::XS
    URI::XSEscape   172804/s              --             -3%            -29%
    URI::Escape     177680/s              3%              --            -27%
    URI::Escape::XS 244537/s             42%             38%              --

    -- uri_escape_not_in
                        Rate   URI::XSEscape     URI::Escape URI::Escape::XS
    URI::XSEscape    85432/s              --             -6%            -33%
    URI::Escape      90649/s              6%              --            -28%
    URI::Escape::XS 126603/s             48%             40%              --

    -- uri_escape_utf8
                       Rate   URI::Escape URI::XSEscape
    URI::Escape     85593/s            --          -96%
    URI::XSEscape 2075799/s         2325%            --

    -- uri_unescape
                         Rate     URI::Escape   URI::XSEscape URI::Escape::XS
    URI::Escape      133877/s              --            -94%            -94%
    URI::XSEscape   2272120/s           1597%              --             -5%
    URI::Escape::XS 2394526/s           1689%              5%              --

Full output for this fork:

    $ BENCH_COUNT=-2 perl -Iblib/lib -Iblib/arch tools/bench.pl
    URI::Escape 5.19 / URI::Escape::XS 0.14 / URI::XSEscape 0.002000
    -- uri_escape
                         Rate     URI::Escape URI::Escape::XS   URI::XSEscape
    URI::Escape      106565/s              --            -94%            -99%
    URI::Escape::XS 1645255/s           1444%              --            -82%
    URI::XSEscape   8989338/s           8336%            446%              --

    -- uri_escape_in
                        Rate   URI::XSEscape     URI::Escape URI::Escape::XS
    URI::XSEscape   155152/s              --            -15%            -38%
    URI::Escape     181581/s             17%              --            -28%
    URI::Escape::XS 252242/s             63%             39%              --

    -- uri_escape_not_in
                        Rate   URI::XSEscape     URI::Escape URI::Escape::XS
    URI::XSEscape    78672/s              --            -12%            -39%
    URI::Escape      89773/s             14%              --            -30%
    URI::Escape::XS 127995/s             63%             43%              --

    -- uri_escape_utf8
                       Rate   URI::Escape URI::XSEscape
    URI::Escape     84022/s            --          -97%
    URI::XSEscape 3058342/s         3540%            --

    -- uri_unescape
                          Rate     URI::Escape URI::Escape::XS   URI::XSEscape
    URI::Escape       134395/s              --            -94%            -99%
    URI::Escape::XS  2068000/s           1439%              --            -86%
    URI::XSEscape   14369594/s          10592%            595%              --

=head1 AUTHORS

=over 4

=item * Gonzalo Diethelm C<< gonzus AT cpan DOT org >>

=item * Sawyer X C<< xsawyerx AT cpan DOT org >>

=back

=head1 THANKS

=over 4

=item * Gisle Aas, for L<URI::Escape>.

=item * Brian Fraser, for the early work.

=item * p5pclub, for the inspiration.

=back
