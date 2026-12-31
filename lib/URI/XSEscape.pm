package URI::XSEscape;

# This module is meant to be loaded by short-lived processes (CGI), so it
# is deliberately kept lean: no strict, no warnings, no Exporter, no parent,
# no Carp. The only module loaded is XSLoader; URI::Escape is only loaded
# when something needs it (see _original() below).

use XSLoader;

our $VERSION = '0.9';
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

Version 0.9

=head1 FORK NOTICE

B<This distribution is an independent fork of
L<https://github.com/gonzus/uri-xsescape> published under the same package name
(C<URI::XSEscape>). It is NOT backward compatible with upstream
C<URI::XSEscape> or with L<URI::Escape>.>

Fork repository: L<https://github.com/bes-internal/uri-xsescape>

Intentional incompatibilities with upstream C<URI::XSEscape> and L<URI::Escape>:

=over 4

=item * B<RFC 2396 escaping (not RFC 3986):> with a single argument,
C<uri_escape> and C<uri_escape_utf8> match C<encodeURIComponent> from
L<URI::Escape::XS> and do NOT escape C<! ' ( ) *>. Upstream C<URI::XSEscape>
and L<URI::Escape> escape those characters.

=item * B<No automatic override of L<URI::Escape>:> L<URI::Escape> is left
untouched unless C<PERL_URI_XSESCAPE> is explicitly set to a true value.

=item * B<Lazy loading:> only L<XSLoader> is loaded on C<use URI::XSEscape>.
L<URI::Escape> (and C<%URI::XSEscape::escapes>) is loaded only when needed.

=item * B<Minimum Perl version:> Perl 5.16 or newer is required (upstream
declares 5.8.9).

=back

If you need a drop-in replacement with the exact output of L<URI::Escape>, use
L<URI::Escape> or the upstream C<gonzus/uri-xsescape> distribution instead.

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

=head1 IMPROVEMENTS OVER UPSTREAM

Compared to upstream L<https://github.com/gonzus/uri-xsescape> (at commit
C<e34e9db>), this fork adds substantial performance, correctness, security,
and modern-Perl changes. Everything listed below is independent of the
RFC 2396 vs RFC 3986 escaping table and can be adopted upstream as-is.

=head2 Performance & XS Architecture

These changes account for the 4.5x–7.1x speedup on single-argument calls and
eliminate the regression on delegated pattern/list calls:

=over 4

=item * B<Compile-time custom ops (C<cv_set_call_checker> + C<XOP> + C<pad_alloc>):>
Single-argument calls whose operand is guaranteed to produce exactly one
scalar (C<CONST>, C<PADSV>, C<RV2SV>, C<AELEM>, C<HELEM>, C<CONCAT>,
C<STRINGIFY>, C<JOIN>, C<SPRINTF>, C<SUBSTR>, C<LC>, C<UC>) are rewritten at
compile time into a single C<OP_CUSTOM> (C<pp_uri_escape>,
C<pp_uri_escape_utf8>, C<pp_uri_unescape>). This removes C<entersub>,
argument stack setup, and per-call mortal SV allocation; results are written
into the op's own C<SVs_PADTMP> target (C<TARG>), just like built-ins such as
C<uc()> and C<lc()>.

=item * B<Direct writes into a reused C<TARG> buffer:>
Removed the intermediate C<Buffer> (F<buffer.h>) and C<gmem>
(F<gmem.h> / F<gmem.c>) layer. The exact encoded length is computed up front,
and C<prepare_target()> reuses an existing plain mutable PV
(C<SvPOK && !SvTHINKFIRST && !SvOOK && !SvMAGICAL> with C<< SvLEN > len >>)
without calling C<sv_setpvn(tgt, "", 0)> or C<SvGROW>.

=item * B<Cache-friendly lookup tables & branchless sizing (F<uri_tables.h>, F<uri.c>):>
Replaced the 2 KB C<char* uri_encode_tbl[256]> pointer array (double
indirection to scattered string literals) with a contiguous 1 KB
C<const char uri_encode_tbl[256][4]> table and a 256-byte
C<uri_need_encode[256]> table for branchless size calculation
(C<escaped += uri_need_encode[(unsigned char) src[s]]>). Replaced C<isxdigit()>
on signed C<char> with a single 256-byte C<uri_decode_tbl[256]> (C<0..15> for
hex digits, C<255> otherwise), checking both digits at once with
C<((hi | lo) & 0xF0) == 0> and strict C<< (length - s) >= 3 >> bounds so
decoding never reads past the input buffer. Internal C helpers are marked
C<URI_INTERNAL> (C<__attribute__((visibility("hidden")))> on GCC/Clang) to
eliminate PLT/GOT indirection in C<-fPIC> shared objects.

=item * B<Zero-copy Latin-1 to UTF-8 percent-encoding:>
C<uri_escape_utf8()> encodes non-UTF-8 strings directly via
C<uri_encode_latin1_utf8_size()> and C<uri_encode_latin1_utf8_raw()> (emitting
6-byte C<%C2/%C3%XX> sequences on the fly) instead of allocating a temporary
mortal SV and calling C<sv_utf8_upgrade()>.

=item * B<No Perl wrappers & direct C<call_sv()> delegation:>
Removed all Perl wrapper subroutines. Two-argument pattern calls and
multi-argument list C<uri_unescape()> dispatch directly from C to cached
L<URI::Escape> coderefs (C<$_orig_*>) via C<call_sv()>, avoiding extra Perl
call frames and matching or outperforming upstream on delegated calls too.

=item * B<Lean CGI startup:>
C<use URI::XSEscape> loads only L<XSLoader> (no C<strict>, C<warnings>,
C<Exporter>, C<parent>, C<Carp>, or L<URI::Escape>).

=back

=head2 Correctness & Modern Perl Compatibility (5.16 – 5.44+)

=over 4

=item * B<UTF-8 flag preservation in C<uri_unescape()>:>
For UTF-8-flagged strings, decoded bytes C<0x80..0xFF> are emitted as UTF-8
encoded characters (C<U+0080..U+00FF>) via C<uri_decode_utf8_raw()> and
C<SvUTF8_on> is preserved on the result, matching L<URI::Escape>.

=item * B<Perl 5.38–5.44+ readiness:>
Removed the hardcoded C<-std=c89 -pedantic -Wall> C<MY::cflags> override from
F<Makefile.PL> (which broke builds against Perl 5.44's C99 F<CORE/inline.h>
and non-GCC compilers); added C<PERL_RC_STACK> support (C<rpp_replace_1_1>) in
custom ops; updated F<ppport.h> from 3.57 to 3.72; switched to C<G_LIST>,
C<SSize_t> + C<EXTEND>, and C<utf8n_to_uvchr()>.

=item * B<Edge-case parity:>
Zero-argument and empty-array calls return C<undef> (matching L<URI::Escape>
and C<0.002000>); C<SvGETMAGIC> is evaluated on the pattern argument;
C<< items > 2 >> is checked before get-magic; double C<FETCH> on tied scalars
in 2-arg forwarding is avoided via C<nomg_copy_if_magic()>; C<local $^W = 0>
silences C<redefined> warnings under C<perl -w> when C<PERL_URI_XSESCAPE=1>.

=back

=head2 Security & Memory-Safety Hardening

=over 4

=item * B<Malformed UTF-8 safety:>
Replaced C<utf8_to_uvchr_buf()> in C<bytes_of()> with C<utf8n_to_uvchr()> and
validated C<clen> (C<0>, C<(STRLEN)-1>, and C<< > end - p >>), fixing an
infinite loop and backwards out-of-bounds read on invalid UTF-8 inputs.

=item * B<Integer overflow checks:>
Guarded C<uri_encode_size()>, C<uri_encode_latin1_utf8_size()>,
C<prepare_target()>, C<escape_to()>, and C<escape_latin1_utf8_to()> against
C<size_t> / C<STRLEN> overflow, and used portable C<%" UVuf "> format
specifiers in error messages.

=item * B<Taint mode (C<perl -T>) correctness:>
Added C<propagate_taint()> to C<do_escape()>, C<do_escape_utf8()>, and
C<do_unescape()> (and preserved taint in C<nomg_copy_if_magic()>), fixing both
taint laundering and sticky taint leakage on reused C<TARG> and forwarded
magical scalars.

=item * B<Refcount, stack & dead-code cleanup:>
Fixed a CV reference-count cycle in C<cv_set_call_checker()> (passing
C<&PL_sv_undef> instead of C<(SV*)cv>); refreshed C<SP> after C<mg_get()>
(guarded by C<UNLIKELY(SvGMAGICAL(sv))>); added defensive C<OPf_KIDS> checks
in C<ck_one_arg()>; deleted unused legacy F<buffer.h>, F<gmem.h>, F<gmem.c>,
C<fill_matrix> / C<uri_encode_matrix>, and C<uri_state_tbl>.

=back

=head2 Testing & Note for Upstream Maintainers

The test suite was expanded to 15 files / 562 tests covering: randomized
fuzzing (F<t/40_fuzz.t>), lazy loading and C<%INC> checks before
L<Test::More> (F<t/50_lazy_load.t>), L<B> op-tree verification for all 12
whitelisted scalar ops and C<ithreads> (F<t/51_custom_op_and_fixes.t>), taint
mode (F<t/52_taint.t>), and exhaustive 256-byte, surrogate, malformed UTF-8,
embedded NUL, and exotic-SV edge cases (F<t/53_edge_cases.t>). Builds and
tests pass cleanly under GCC 15
(C<-Wall -Wextra -Wstrict-prototypes -Wwrite-strings>) and UBSan.

B<For upstream maintainers:> None of the performance, safety, or Perl 5.44+
improvements depend on RFC 2396 escaping. Upstream can adopt them directly by
keeping C<! ' ( ) *> marked as escaped in C<uri_need_encode> /
C<uri_encode_tbl> and retaining its default C<PERL_URI_XSESCAPE> behavior.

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

=item * Vladimir Varlamov C<< bes.internal AT gmail DOT com >> (fork maintainer)

=item * Gonzalo Diethelm C<< gonzus AT cpan DOT org >> (original author)

=item * Sawyer X C<< xsawyerx AT cpan DOT org >> (original co-author)

=back

=head1 LICENSE

MIT License. Copyright (c) 2016 Gonzalo Diethelm (upstream); fork modifications
copyright (c) 2019-2026 Vladimir Varlamov. See F<LICENSE>.

=head1 THANKS

=over 4

=item * Gisle Aas, for L<URI::Escape>.

=item * Brian Fraser, for the early work.

=item * p5pclub, for the inspiration.

=back
