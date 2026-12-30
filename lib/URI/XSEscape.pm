package URI::XSEscape;

# This module is meant to be loaded by short-lived processes (CGI), so it
# is deliberately kept lean: no strict, no warnings, no Exporter, no parent,
# no Carp. The only module loaded is XSLoader; URI::Escape is only loaded
# when something needs it (see _original() below).

use XSLoader;

our $VERSION = '0.002000';
XSLoader::load( 'URI::XSEscape', $VERSION );

our (%escapes, $_orig_escape, $_orig_escape_utf8, $_orig_unescape);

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
    return if $_orig_escape;
    require URI::Escape;
    $_orig_escape      = \&URI::Escape::uri_escape;
    $_orig_escape_utf8 = \&URI::Escape::uri_escape_utf8;
    $_orig_unescape    = \&URI::Escape::uri_unescape;
    *escapes = \%URI::Escape::escapes;
}

# Replace the functions in URI::Escape only if explicitly asked to:
#   PERL_URI_XSESCAPE unset or 0 => no (default)
#   PERL_URI_XSESCAPE=1          => yes
if ($ENV{'PERL_URI_XSESCAPE'}) {
    _original();
    local $^W = 0;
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
single argument, this fork runs 68 to 156 times faster than
L<URI::Escape> and 4 to 8 times faster than L<URI::Escape::XS>. C<uri_escape_utf8> runs
about 102 times faster than L<URI::Escape> (there is no L<URI::Escape::XS>
equivalent to compare with). With a second argument
(a pattern), the work is delegated directly to L<URI::Escape> via C<call_sv>, so
there is no gain over calling L<URI::Escape> directly, and it is a little slower
because of the extra call.

Compared to the upstream distribution
(L<https://github.com/gonzus/uri-xsescape> at commit e34e9db, run with
C<PERL_URI_XSESCAPE=0>), measured back-to-back on the same machine with the same
benchmark, in calls per second:

    case                 upstream      this fork   this fork / upstream
    uri_escape          1,208,847      5,714,984                   4.7x
    uri_escape_utf8     1,563,925      7,070,669                   4.5x
    uri_unescape        2,036,742     14,480,712                   7.1x
    uri_escape_in         119,510        129,885                   1.1x
    uri_escape_not_in      68,789         69,132                   1.0x

What makes the difference: no Perl wrapper around the XS functions (including
direct C<call_sv> delegation on pattern/list calls), the result is written
straight into the reused target SV with its exact size (using compact tables and
encoding Latin-1 strings to UTF-8 on the fly without a temporary SV copy), and a
call with a single scalar argument (C<uri_escape($x)>, C<uri_escape($h{k})>, ...)
is compiled to one op, without a sub call. Calls through a code reference
(C<< $f->($x) >>) or with an array argument are normal calls and were 15% to 35%
slower than that in my measurements.

Note that C<uri_escape> here follows C<encodeURIComponent> and does not escape
C<! ' ( ) *>, so it does not return the same string as L<URI::Escape> (it does
return the same as L<URI::Escape::XS>). See the fork notice above.

Full output (C<BENCH_COUNT=-2>, Perl 5.36.0; C<URI::XSEscape (upstream)> was
measured back-to-back from commit e34e9db with C<PERL_URI_XSESCAPE=0> and merged
into the same tables alongside L<URI::Escape>, L<URI::Escape::XS>, and
C<URI::XSEscape (fork)>):

    URI::Escape 5.19 / URI::Escape::XS 0.14 / URI::XSEscape 0.002000
    -- uri_escape
                                  Rate URI::Escape URI::XSEscape (upstream) URI::Escape::XS URI::XSEscape (fork)
    URI::Escape                84468/s          --                     -93%            -93%                 -99%
    URI::XSEscape (upstream) 1208847/s       1331%                       --             -6%                 -79%
    URI::Escape::XS          1288919/s       1426%                       7%              --                 -77%
    URI::XSEscape (fork)     5714984/s       6666%                     373%            343%                   --

    -- uri_escape_in
                                 Rate URI::XSEscape (upstream) URI::XSEscape (fork) URI::Escape URI::Escape::XS
    URI::XSEscape (upstream) 119510/s                       --                  -8%        -19%            -36%
    URI::XSEscape (fork)     129885/s                       9%                   --        -12%            -30%
    URI::Escape              147344/s                      23%                  13%          --            -21%
    URI::Escape::XS          186657/s                      56%                  44%         27%              --

    -- uri_escape_not_in
                                Rate URI::XSEscape (upstream) URI::XSEscape (fork) URI::Escape URI::Escape::XS
    URI::XSEscape (upstream) 68789/s                       --                   0%         -4%            -28%
    URI::XSEscape (fork)     69132/s                       0%                   --         -4%            -28%
    URI::Escape              71837/s                       4%                   4%          --            -25%
    URI::Escape::XS          96010/s                      40%                  39%         34%              --

    -- uri_escape_utf8
                                  Rate URI::Escape URI::XSEscape (upstream) URI::XSEscape (fork)
    URI::Escape                69433/s          --                     -96%                 -99%
    URI::XSEscape (upstream) 1563925/s       2152%                       --                 -78%
    URI::XSEscape (fork)     7070669/s      10083%                     352%                   --

    -- uri_unescape
                                   Rate URI::Escape URI::Escape::XS URI::XSEscape (upstream) URI::XSEscape (fork)
    URI::Escape                 92581/s          --            -95%                     -95%                 -99%
    URI::Escape::XS           1729076/s       1768%              --                     -15%                 -88%
    URI::XSEscape (upstream)  2036742/s       2100%             18%                       --                 -86%
    URI::XSEscape (fork)     14480712/s      15541%            737%                     611%                   --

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
