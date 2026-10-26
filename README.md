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

Measured with `tools/bench.pl` (set `BENCH_COUNT=-2` to run each case for 2
CPU seconds), Perl 5.36.0 on Linux (WSL2), [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) 5.19 and
[URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS) 0.14. Absolute numbers change from one run and one machine to
another; compare the ratios between rows of the same run.

For the common cases, which are calling `uri_escape` or `uri_unescape` with a
single argument, this fork runs more than 80 times faster than
[URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) and 5 to 7 times faster than [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS). `uri_escape_utf8` runs
about 36 times faster than [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) (there is no [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS)
equivalent to compare with). With a second argument
(a pattern), the work is delegated to [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape), so there is no gain, and it
is a little slower because of the extra call.

Compared to the upstream distribution
([gonzus/uri-xsescape](https://github.com/gonzus/uri-xsescape) at commit e34e9db, run with
`PERL_URI_XSESCAPE=0`), same machine, same benchmark, in calls per second:

| case              |    upstream |        this fork | this fork / upstream |
|-------------------|------------:|-----------------:|---------------------:|
| uri_escape        |   1,678,356 |        8,989,338 |                 5.4x |
| uri_escape_utf8   |   2,075,799 |        3,058,342 |                 1.5x |
| uri_unescape      |   2,272,120 |       14,369,594 |                 6.3x |
| uri_escape_in     |     172,804 |          155,152 |                 0.9x |
| uri_escape_not_in |      85,432 |           78,672 |                 0.9x |

What makes the difference: no Perl wrapper around the XS functions, the result
is written straight into the result SV with its exact size, and a call with a
single scalar argument (`uri_escape($x)`, `uri_escape($h{k})`, ...) is compiled
to one op, without a sub call. Calls through a code reference (`$f->($x)`) or
with an array argument are normal calls and were 15% to 35% slower than that in my measurements.
The two last rows are within the noise of the benchmark (both delegate to
[URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape)).

Note that `uri_escape` here follows `encodeURIComponent` and does not escape
`! ' ( ) *`, so it does not return the same string as [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) (it does
return the same as [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS)). See the fork notice above.

Full output for upstream (built from commit e34e9db, running `tools/bench.pl`
of this fork, which accepts `BENCH_COUNT`):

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

# AUTHORS

- Gonzalo Diethelm `gonzus AT cpan DOT org`
- Sawyer X `xsawyerx AT cpan DOT org`

# THANKS

- Gisle Aas, for [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).
- Brian Fraser, for the early work.
- p5pclub, for the inspiration.
