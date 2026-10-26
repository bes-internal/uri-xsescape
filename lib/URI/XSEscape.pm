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

For the common case, which is calling C<uri_escape> with a single
argument, and calling C<uri_unescape>, L<URI::XSEscape> runs between
25 and 34 times faster than L<URI::Escape>. The other cases are also
faster, but the difference is not that noticeable.

    $ PERL_URI_XSESCAPE=0 perl -Iblib/lib -Iblib/arch tools/bench.pl
    URI::Escape 3.31 / URI::Escape::XS 0.13 / URI::XSEscape 0.000004
    -- uri_escape
                        Rate     URI::Escape URI::Escape::XS   URI::XSEscape
    URI::Escape       50839/s              --            -95%            -97%
    URI::Escape::XS  961538/s           1791%              --            -47%
    URI::XSEscape   1818182/s           3476%             89%              --

    -- uri_escape_in
                        Rate     URI::Escape URI::Escape::XS   URI::XSEscape
    URI::Escape     107991/s              --            -16%            -83%
    URI::Escape::XS 129032/s             19%              --            -80%
    URI::XSEscape   641026/s            494%            397%              --

    -- uri_escape_not_in
                    Rate   URI::XSEscape     URI::Escape URI::Escape::XS
    URI::XSEscape   39968/s              --            -11%            -37%
    URI::Escape     45147/s             13%              --            -29%
    URI::Escape::XS 63939/s             60%             42%              --

    -- uri_escape_utf8
                    Rate   URI::Escape URI::XSEscape
    URI::Escape     40519/s            --          -96%
    URI::XSEscape 1098901/s         2612%            --

    -- uri_unescape
                        Rate     URI::Escape URI::Escape::XS   URI::XSEscape
    URI::Escape       74019/s              --            -93%            -96%
    URI::Escape::XS 1086957/s           1368%              --            -43%
    URI::XSEscape   1923077/s           2498%             77%              --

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
