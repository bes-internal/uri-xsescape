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
single argument, this fork runs 68 to 156 times faster than
[URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) and 4 to 8 times faster than [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS). `uri_escape_utf8` runs
about 102 times faster than [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) (there is no [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS)
equivalent to compare with). With a second argument
(a pattern), the work is delegated directly to [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) via `call_sv`, so
there is no gain over calling [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) directly, and it is a little slower
because of the extra call.

Compared to the upstream distribution
([gonzus/uri-xsescape](https://github.com/gonzus/uri-xsescape) at commit e34e9db, run with
`PERL_URI_XSESCAPE=0`), measured back-to-back on the same machine with the same
benchmark, in calls per second:

| case              |    upstream |        this fork | this fork / upstream |
|-------------------|------------:|-----------------:|---------------------:|
| uri_escape        |   1,208,847 |        5,714,984 |                 4.7x |
| uri_escape_utf8   |   1,563,925 |        7,070,669 |                 4.5x |
| uri_unescape      |   2,036,742 |       14,480,712 |                 7.1x |
| uri_escape_in     |     119,510 |          129,885 |                 1.1x |
| uri_escape_not_in |      68,789 |           69,132 |                 1.0x |

What makes the difference: no Perl wrapper around the XS functions (including
direct `call_sv` delegation on pattern/list calls), the result is written
straight into the reused target SV with its exact size (using compact tables and
encoding Latin-1 strings to UTF-8 on the fly without a temporary SV copy), and a
call with a single scalar argument (`uri_escape($x)`, `uri_escape($h{k})`, ...)
is compiled to one op, without a sub call. Calls through a code reference
(`$f->($x)`) or with an array argument are normal calls and were 15% to 35%
slower than that in my measurements.

Note that `uri_escape` here follows `encodeURIComponent` and does not escape
`! ' ( ) *`, so it does not return the same string as [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) (it does
return the same as [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS)). See the fork notice above.

Full output (`BENCH_COUNT=-2`, Perl 5.36.0; `URI::XSEscape (upstream)` was
measured back-to-back from commit e34e9db with `PERL_URI_XSESCAPE=0` and merged
into the same tables alongside `URI::Escape`, `URI::Escape::XS`, and
`URI::XSEscape (fork)`):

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

# AUTHORS

- Gonzalo Diethelm `gonzus AT cpan DOT org`
- Sawyer X `xsawyerx AT cpan DOT org`

# THANKS

- Gisle Aas, for [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).
- Brian Fraser, for the early work.
- p5pclub, for the inspiration.
