# NAME

URI::XSEscape - Fast XS URI-escaping library, compatible with `encodeURIComponent` from [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS).

# VERSION

Version 0.9

# FORK NOTICE

**This distribution is an independent fork of [gonzus/uri-xsescape](https://github.com/gonzus/uri-xsescape)
published under the same package name (`URI::XSEscape`). It is NOT backward
compatible with upstream `URI::XSEscape` or with [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).**

Fork repository: [bes-internal/uri-xsescape](https://github.com/bes-internal/uri-xsescape)

Intentional incompatibilities with upstream `URI::XSEscape` and `URI::Escape`:

- **RFC 2396 escaping (not RFC 3986):** with a single argument, `uri_escape`
  and `uri_escape_utf8` match `encodeURIComponent` from [URI::Escape::XS](https://metacpan.org/pod/URI%3A%3AEscape%3A%3AXS)
  and do NOT escape `! ' ( ) *`. Upstream `URI::XSEscape` and [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape)
  escape those characters.
- **No automatic override of `URI::Escape`:** `URI::Escape` is left untouched
  unless `PERL_URI_XSESCAPE` is explicitly set to a true value.
- **Lazy loading:** only [XSLoader](https://metacpan.org/pod/XSLoader) is loaded on `use URI::XSEscape`.
  [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) (and `%URI::XSEscape::escapes`) is loaded only when needed.
- **Minimum Perl version:** Perl 5.16 or newer is required (upstream declares 5.8.9).

If you need a drop-in replacement with the exact output of [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape),
use [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape) or the upstream `gonzus/uri-xsescape` distribution instead.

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

# IMPROVEMENTS OVER UPSTREAM

Compared to upstream [gonzus/uri-xsescape](https://github.com/gonzus/uri-xsescape)
(at commit `e34e9db`), this fork adds substantial performance, correctness,
security, and modern-Perl changes. Everything listed below is independent of
the RFC 2396 vs RFC 3986 escaping table and can be adopted upstream as-is.

## Performance & XS Architecture

These changes account for the 4.5x–7.1x speedup on single-argument calls and
eliminate the regression on delegated pattern/list calls:

- **Compile-time custom ops (`cv_set_call_checker` + `XOP` + `pad_alloc`):**
  Single-argument calls whose operand is guaranteed to produce exactly one
  scalar (`CONST`, `PADSV`, `RV2SV`, `AELEM`, `HELEM`, `CONCAT`, `STRINGIFY`,
  `JOIN`, `SPRINTF`, `SUBSTR`, `LC`, `UC`) are rewritten at compile time into
  a single `OP_CUSTOM` (`pp_uri_escape`, `pp_uri_escape_utf8`,
  `pp_uri_unescape`). This removes `entersub`, argument stack setup, and
  per-call mortal SV allocation; results are written into the op's own
  `SVs_PADTMP` target (`TARG`), just like built-ins such as `uc()` and `lc()`.
- **Direct writes into a reused `TARG` buffer:**
  Removed the intermediate `Buffer` (`buffer.h`) and `gmem`
  (`gmem.h` / `gmem.c`) layer. The exact encoded length is computed up front,
  and `prepare_target()` reuses an existing plain mutable PV
  (`SvPOK && !SvTHINKFIRST && !SvOOK && !SvMAGICAL` with `SvLEN > len`)
  without calling `sv_setpvn(tgt, "", 0)` or `SvGROW`.
- **Cache-friendly lookup tables & branchless sizing (`uri_tables.h`, `uri.c`):**
  - Replaced the 2 KB `char* uri_encode_tbl[256]` pointer array (which caused
    double indirection to scattered string literals) with a contiguous 1 KB
    `const char uri_encode_tbl[256][4]` table.
  - Added a 256-byte `uri_need_encode[256]` table for branchless size
    calculation (`escaped += uri_need_encode[(unsigned char) src[s]]`).
  - Replaced `isxdigit()` on signed `char` with a single 256-byte
    `uri_decode_tbl[256]` (`0..15` for hex digits, `255` otherwise), checking
    both digits at once with `((hi | lo) & 0xF0) == 0` and strict
    `(length - s) >= 3` bounds so decoding never reads past the input buffer.
  - Marked internal C helpers `URI_INTERNAL` (`__attribute__((visibility("hidden")))`
    on GCC/Clang) to eliminate PLT/GOT indirection in `-fPIC` shared objects.
- **Zero-copy Latin-1 to UTF-8 percent-encoding:**
  `uri_escape_utf8()` encodes non-UTF-8 strings directly via
  `uri_encode_latin1_utf8_size()` and `uri_encode_latin1_utf8_raw()` (emitting
  6-byte `%C2/%C3%XX` sequences on the fly) instead of allocating a temporary
  mortal SV and calling `sv_utf8_upgrade()`.
- **No Perl wrappers & direct `call_sv()` delegation:**
  Removed all Perl wrapper subroutines. Two-argument pattern calls and
  multi-argument list `uri_unescape()` dispatch directly from C to cached
  `URI::Escape` coderefs (`$_orig_*`) via `call_sv()`, avoiding extra Perl
  call frames and matching or outperforming upstream on delegated calls too.
- **Lean CGI startup:**
  `use URI::XSEscape` loads only `XSLoader` (no `strict`, `warnings`,
  `Exporter`, `parent`, `Carp`, or `URI::Escape`).

## Correctness & Modern Perl Compatibility (5.16 – 5.44+)

- **UTF-8 flag preservation in `uri_unescape()`:**
  For UTF-8-flagged strings, decoded bytes `0x80..0xFF` are emitted as UTF-8
  encoded characters (`U+0080..U+00FF`) via `uri_decode_utf8_raw()` and
  `SvUTF8_on` is preserved on the result, matching `URI::Escape`.
- **Perl 5.38–5.44+ readiness:**
  Removed the hardcoded `-std=c89 -pedantic -Wall` `MY::cflags` override from
  `Makefile.PL` (which broke builds against Perl 5.44's C99 `CORE/inline.h`
  and non-GCC compilers); added `PERL_RC_STACK` support (`rpp_replace_1_1`) in
  custom ops; updated `ppport.h` from 3.57 to 3.72; switched to `G_LIST`,
  `SSize_t` + `EXTEND`, and `utf8n_to_uvchr()`.
- **Edge-case parity:**
  Zero-argument and empty-array calls return `undef` (matching `URI::Escape`
  and `0.002000`); `SvGETMAGIC` is evaluated on the pattern argument;
  `items > 2` is checked before get-magic; double `FETCH` on tied scalars in
  2-arg forwarding is avoided via `nomg_copy_if_magic()`; `local $^W = 0`
  silences `redefined` warnings under `perl -w` when `PERL_URI_XSESCAPE=1`.

## Security & Memory-Safety Hardening

- **Malformed UTF-8 safety:** Replaced `utf8_to_uvchr_buf()` in `bytes_of()`
  with `utf8n_to_uvchr()` and validated `clen` (`0`, `(STRLEN)-1`, and
  `> end - p`), fixing an infinite loop and backwards out-of-bounds read on
  invalid UTF-8 inputs.
- **Integer overflow checks:** Guarded `uri_encode_size()`,
  `uri_encode_latin1_utf8_size()`, `prepare_target()`, `escape_to()`, and
  `escape_latin1_utf8_to()` against `size_t` / `STRLEN` overflow, and used
  portable `%" UVuf "` format specifiers in error messages.
- **Taint mode (`perl -T`) correctness:** Added `propagate_taint()` to
  `do_escape()`, `do_escape_utf8()`, and `do_unescape()` (and preserved taint
  in `nomg_copy_if_magic()`), fixing both taint laundering and sticky taint
  leakage on reused `TARG` and forwarded magical scalars.
- **Refcount, stack & dead-code cleanup:** Fixed a CV reference-count cycle
  in `cv_set_call_checker()` (passing `&PL_sv_undef` instead of `(SV*)cv`);
  refreshed `SP` after `mg_get()` (guarded by `UNLIKELY(SvGMAGICAL(sv))`);
  added defensive `OPf_KIDS` checks in `ck_one_arg()`; deleted unused legacy
  `buffer.h`, `gmem.h`, `gmem.c`, `fill_matrix` / `uri_encode_matrix`, and
  `uri_state_tbl`.

## Testing & Note for Upstream Maintainers

The test suite was expanded to 15 files / 562 tests covering: randomized
fuzzing (`t/40_fuzz.t`), lazy loading and `%INC` checks before `Test::More`
(`t/50_lazy_load.t`), `B` op-tree verification for all 12 whitelisted scalar
ops and `ithreads` (`t/51_custom_op_and_fixes.t`), taint mode (`t/52_taint.t`),
and exhaustive 256-byte, surrogate, malformed UTF-8, embedded NUL, and
exotic-SV edge cases (`t/53_edge_cases.t`). Builds and tests pass cleanly
under GCC 15 (`-Wall -Wextra -Wstrict-prototypes -Wwrite-strings`) and UBSan.

**For upstream maintainers:** None of the performance, safety, or Perl 5.44+
improvements depend on RFC 2396 escaping. Upstream can adopt them directly by
keeping `! ' ( ) *` marked as escaped in `uri_need_encode` / `uri_encode_tbl`
and retaining its default `PERL_URI_XSESCAPE` behavior.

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

- Vladimir Varlamov `bes.internal AT gmail DOT com` (fork maintainer)
- Gonzalo Diethelm `gonzus AT cpan DOT org` (original author)
- Sawyer X `xsawyerx AT cpan DOT org` (original co-author)

# LICENSE

MIT License. Copyright (c) 2016 Gonzalo Diethelm (upstream); fork modifications
copyright (c) 2019-2026 Vladimir Varlamov. See [LICENSE](LICENSE).

# THANKS

- Gisle Aas, for [URI::Escape](https://metacpan.org/pod/URI%3A%3AEscape).
- Brian Fraser, for the early work.
- p5pclub, for the inspiration.
