# NAME

URI::XSEscape - Fast XS URI-escaping library, compatible with `encodeURIComponent` from [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS).

# VERSION

Version 0.002000

# FORK NOTICE

This is a fork of [gonzus/uri-xsescape](https://github.com/gonzus/uri-xsescape), kept for
backward compatibility with `encodeURIComponent` from [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS).
Escaping follows RFC 2396 ("mark" characters are left alone), not RFC 3986
as [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) does. If you need the exact output of [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape), use
that module or the upstream distribution instead.

With a single argument, `uri_escape` and `uri_escape_utf8` do NOT escape:

    A-Z a-z 0-9 - _ . ! ~ * ' ( )

Everything else is escaped as `%XX` (upper case hex digits), including:

    space " # $ % & + , / : ; < = > ? @ [ \ ] ^ ` { | } and all bytes >= 0x80

The only difference with [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) is that the latter also escapes
`! * ' ( )`.

# SYNOPSIS

    use URI::XSEscape qw(uri_escape uri_escape_utf8 uri_unescape);

    my $escaped   = uri_escape("a b!");        # "a%20b!"
    my $unescaped = uri_unescape($escaped);    # "a b!"

    # or, without importing anything
    my $e = URI::XSEscape::uri_escape("a b!");

# DESCRIPTION

Call the functions of [URI::XSEscape](https://metacpan.org/pod/URI%3A%3AXSEscape) directly (or import them) to get
a faster C implementation. With a single argument, `uri_escape` and
`uri_escape_utf8` are compatible with `encodeURIComponent` from
[URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS): the characters `! ' ( ) * - . _ ~` are not escaped.
This differs from [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape), which escapes `! ' ( ) *`.

By default [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) is left untouched. Only if the environment
variable `PERL_URI_XSESCAPE` is set to a true value, the methods in
[URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) will be overwritten with the ones in this module.

The module is meant for short-lived processes such as CGI: it loads
nothing but [XSLoader](https://metacpan.org/pod/XSLoader). [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) is only loaded when it is really
needed, that is, when `uri_escape` or `uri_escape_utf8` get a second
argument (a pattern), when `uri_unescape` is called with several
arguments in list context, or when `%escapes` is imported. In those cases
the work is delegated to [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).

# METHODS/ATTRIBUTES

These match the API described in [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).

Please see those modules for documentation on what these methods and
attributes are.

## uri\_escape

## uri\_escape\_utf8

## uri\_unescape

# BENCHMARKS

For the common case, which is calling `uri_escape` with a single
argument, and calling `uri_unescape`, [URI::XSEscape](https://metacpan.org/pod/URI%3A%3AXSEscape) runs between
25 and 34 times faster than [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape). The other cases are also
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

# AUTHORS

- Gonzalo Diethelm `gonzus AT cpan DOT org`
- Sawyer X `xsawyerx AT cpan DOT org`

# THANKS

- Gisle Aas, for [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).
- Brian Fraser, for the early work.
- p5pclub, for the inspiration.
