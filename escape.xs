#define PERL_NO_GET_CONTEXT     /* we want efficiency */
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"
#include "ppport.h"

#include "uri.h"

/*
 * Look up the cached coderef for the real function in URI::Escape, loading
 * URI::Escape lazily on first use. Calling it directly via call_sv() avoids
 * an extra Perl wrapper frame on delegated calls.
 */
static SV* get_orig_cv(pTHX_ const char* varname)
{
    SV* sv = get_sv(varname, 0);
    if (UNLIKELY(!sv || !SvROK(sv))) {
        dSP;
        ENTER;
        SAVETMPS;
        PUSHMARK(SP);
        call_pv("URI::XSEscape::_original", G_VOID | G_DISCARD);
        FREETMPS;
        LEAVE;
        sv = get_sv(varname, 0);
        if (UNLIKELY(!sv || !SvROK(sv))) {
            croak("URI::XSEscape internal error: failed to load URI::Escape");
        }
    }
    return sv;
}

/*
 * Call a cached URI::Escape coderef with exactly our own arguments;
 * its return values replace ours on the stack. Only to be used inside
 * PPCODE, and only for the rare cases that we do not handle in C.
 */
#define FORWARD_ARGS(varname, gimme) \
    STMT_START { \
        SV* cv_ = get_orig_cv(aTHX_ (varname)); \
        SSize_t i_; \
        SP = PL_stack_base + ax - 1; \
        EXTEND(SP, items); \
        PUSHMARK(SP); \
        for (i_ = 0; i_ < items; ++i_) { \
            PUSHs(ST(i_)); \
        } \
        PUTBACK; \
        call_sv(cv_, gimme); \
        SPAGAIN; \
    } STMT_END

static SV* nomg_copy_if_magic(pTHX_ SV* sv)
{
    if (SvGMAGICAL(sv)) {
        SV* copy = sv_newmortal();
        sv_setsv_flags(copy, sv, SV_NOSTEAL);
        if (UNLIKELY(TAINTING_get && SvTAINTED(sv))) {
            SvTAINTED_on(copy);
        }
        return copy;
    }
    return sv;
}

#define FORWARD_PATTERN(varname, s0, s1) \
    STMT_START { \
        SV* cv_ = get_orig_cv(aTHX_ (varname)); \
        SV* a0_ = nomg_copy_if_magic(aTHX_ (s0)); \
        SV* a1_ = nomg_copy_if_magic(aTHX_ (s1)); \
        SP = PL_stack_base + ax - 1; \
        EXTEND(SP, 2); \
        PUSHMARK(SP); \
        PUSHs(a0_); \
        PUSHs(a1_); \
        PUTBACK; \
        call_sv(cv_, G_SCALAR); \
        SPAGAIN; \
    } STMT_END

static int is_ascii(const char* str, STRLEN len)
{
    STRLEN i;
    for (i = 0; i < len; ++i) {
        if ((unsigned char) str[i] & 0x80) {
            return 0;
        }
    }
    return 1;
}

/*
 * Get the bytes to escape, like URI::Escape does: a string with the UTF-8
 * flag on is downgraded, and it is an error if that is not possible.
 * Get magic must have been called already.
 */
static const char* bytes_of(pTHX_ SV* sv, STRLEN* len)
{
    SV* copy;
    const char* str = SvPV_nomg_const(sv, *len);

    /* a string that is only ASCII has the same bytes either way */
    if (!SvUTF8(sv) || is_ascii(str, *len)) {
        return str;
    }

    copy = sv_newmortal();
    sv_setpvn(copy, str, *len);
    SvUTF8_on(copy);
    if (!sv_utf8_downgrade(copy, 1)) {
        const U8* p = (const U8*) str;
        const U8* end = p + *len;
        while (p < end) {
            STRLEN clen = 0;
            UV c = utf8n_to_uvchr(p, (STRLEN) (end - p), &clen, 0);
            if (clen == 0 || clen == (STRLEN) -1 || clen > (STRLEN) (end - p)) {
                p++;
                continue;
            }
            if (c > 0xFF) {
                croak("Can't escape \\x{%04" UVXf "}, try uri_escape_utf8() instead", c);
            }
            p += clen;
        }
        croak("Can't escape string, try uri_escape_utf8() instead");
    }
    return SvPV_const(copy, *len);
}

/*
 * The result is written directly into the target SV, which is either the
 * pad target of the calling op or a new mortal. It has to be sized exactly:
 * there is room for len bytes plus the NUL terminator.
 */
static char* prepare_target(pTHX_ SV* tgt, STRLEN len)
{
    if (UNLIKELY(len == (STRLEN) -1)) {
        croak("URI::XSEscape: string too long");
    }
    if (LIKELY(SvPOK(tgt) && !SvTHINKFIRST(tgt) && !SvOOK(tgt) && !SvMAGICAL(tgt))) {
        if (LIKELY(SvLEN(tgt) > len)) {
            return SvPVX(tgt);
        }
        return SvGROW(tgt, len + 1);
    }
    sv_setpvn(tgt, "", 0);  /* also gets rid of copy-on-write */
    SvUTF8_off(tgt);
    return SvGROW(tgt, len + 1);
}

static void finish_target(pTHX_ SV* tgt, STRLEN len)
{
    SvCUR_set(tgt, len);
    *SvEND(tgt) = '\0';
    SvPOK_only(tgt);
}

static void escape_to(pTHX_ SV* tgt, const char* src, STRLEN slen)
{
    STRLEN want = uri_encode_size(src, slen);
    char* out;
    STRLEN got;
    if (UNLIKELY(want == (STRLEN) -1 || want < slen)) {
        croak("URI::XSEscape: encoded string too long");
    }
    out = prepare_target(aTHX_ tgt, want);
    got = uri_encode_raw(src, slen, out);
    if (UNLIKELY(got != want)) {
        croak("URI::XSEscape internal error: wrote %" UVuf " bytes instead of %" UVuf,
              (UV) got, (UV) want);
    }
    finish_target(aTHX_ tgt, got);
}

static void escape_latin1_utf8_to(pTHX_ SV* tgt, const char* src, STRLEN slen)
{
    STRLEN want = uri_encode_latin1_utf8_size(src, slen);
    char* out;
    STRLEN got;
    if (UNLIKELY(want == (STRLEN) -1 || want < slen)) {
        croak("URI::XSEscape: encoded string too long");
    }
    out = prepare_target(aTHX_ tgt, want);
    got = uri_encode_latin1_utf8_raw(src, slen, out);
    if (UNLIKELY(got != want)) {
        croak("URI::XSEscape internal error: wrote %" UVuf " bytes instead of %" UVuf,
              (UV) got, (UV) want);
    }
    finish_target(aTHX_ tgt, got);
}

static void propagate_taint(pTHX_ SV* tgt, SV* src)
{
    if (UNLIKELY(TAINTING_get)) {
        if (SvTAINTED(src)) {
            SvTAINTED_on(tgt);
        } else {
            SvTAINTED_off(tgt);
        }
    }
}

/*
 * These take the argument after get magic and a check for undef; the
 * argument must not be the target.
 */
static void do_escape(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    if (UNLIKELY(SvROK(string))) {
        croak("uri_escape's mandatory first argument must be a string or number");
    }
    sstr = bytes_of(aTHX_ string, &slen);
    escape_to(aTHX_ tgt, sstr, slen);
    propagate_taint(aTHX_ tgt, string);
}

static void do_escape_utf8(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    if (UNLIKELY(SvROK(string))) {
        croak("uri_escape_utf8's mandatory first argument must be a string or number");
    }
    sstr = SvPV_nomg_const(string, slen);
    if (SvUTF8(string)) {
        escape_to(aTHX_ tgt, sstr, slen);
    } else {
        escape_latin1_utf8_to(aTHX_ tgt, sstr, slen);
    }
    propagate_taint(aTHX_ tgt, string);
}

static void do_unescape(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    char* out;
    STRLEN got;
    if (UNLIKELY(SvROK(string))) {
        croak("uri_unescape's mandatory first argument must be a string");
    }
    sstr = SvPV_nomg_const(string, slen);
    out = prepare_target(aTHX_ tgt, slen);
    /* a string with characters, not bytes, gives a string with characters */
    got = SvUTF8(string) ? uri_decode_utf8_raw(sstr, slen, out)
                         : uri_decode_raw(sstr, slen, out);
    if (UNLIKELY(got > slen)) {
        croak("URI::XSEscape internal error: wrote %" UVuf " bytes for %" UVuf,
              (UV) got, (UV) slen);
    }
    finish_target(aTHX_ tgt, got);
    if (SvUTF8(string)) {
        SvUTF8_on(tgt);
    }
    propagate_taint(aTHX_ tgt, string);
}

/*
 * Calls with a single argument, that is the usual case, are compiled to a
 * single op that does not need a sub call, nor arguments on the stack, nor
 * a new SV for the result. See ck_one_arg below.
 */
#ifdef PERL_RC_STACK
#define DEFINE_PP(name, func) \
    static OP* name(pTHX) \
    { \
        dTARGET; \
        SV* sv = *PL_stack_sp; \
        SvGETMAGIC(sv); \
        if (UNLIKELY(!SvOK(sv))) { \
            rpp_replace_1_1(&PL_sv_undef); \
        } else { \
            if (UNLIKELY(sv == TARG)) { \
                sv = sv_mortalcopy(sv); \
            } \
            func(aTHX_ TARG, sv); \
            rpp_replace_1_1(TARG); \
        } \
        return NORMAL; \
    }
#else
#define DEFINE_PP(name, func) \
    static OP* name(pTHX) \
    { \
        dSP; \
        dTARGET; \
        SV* sv = TOPs; \
        if (UNLIKELY(SvGMAGICAL(sv))) { \
            mg_get(sv); \
            SPAGAIN; \
        } \
        if (UNLIKELY(!SvOK(sv))) { \
            SETs(&PL_sv_undef); \
        } else { \
            if (UNLIKELY(sv == TARG)) { \
                sv = sv_mortalcopy(sv); \
            } \
            func(aTHX_ TARG, sv); \
            SETs(TARG); \
        } \
        RETURN; \
    }
#endif

DEFINE_PP(pp_uri_escape, do_escape)
DEFINE_PP(pp_uri_escape_utf8, do_escape_utf8)
DEFINE_PP(pp_uri_unescape, do_unescape)

static XOP xop_uri_escape;
static XOP xop_uri_escape_utf8;
static XOP xop_uri_unescape;

static int is_scalar_op(const OP* o)
{
    /* only ops that always give exactly one value, in any context */
    switch (o->op_type) {
    case OP_CONST:
    case OP_PADSV:
    case OP_RV2SV:
    case OP_AELEM:
    case OP_HELEM:
    case OP_CONCAT:
    case OP_STRINGIFY:
    case OP_JOIN:
    case OP_SPRINTF:
    case OP_SUBSTR:
    case OP_LC:
    case OP_UC:
        return 1;
    default:
        return 0;
    }
}

static OP* ck_one_arg(pTHX_ OP* entersubop, Perl_ppaddr_t pp)
{
    OP* pushop;
    OP* aop;
    OP* cvop;
    OP* newop;

    /* In all the cases we do not take care of, the usual processing of the
     * arguments has to happen, as if there was no call checker at all. */
    if (entersubop->op_private & OPpENTERSUB_AMPER) {
        return ck_entersub_args_list(entersubop);
    }

    if (!(entersubop->op_flags & OPf_KIDS)) {
        return ck_entersub_args_list(entersubop);
    }
    pushop = cUNOPx(entersubop)->op_first;
    if (!OpHAS_SIBLING(pushop)) {
        if (!(pushop->op_flags & OPf_KIDS)) {
            return ck_entersub_args_list(entersubop);
        }
        pushop = cUNOPx(pushop)->op_first;
    }
    aop = OpSIBLING(pushop);
    if (!aop || !OpHAS_SIBLING(aop)) {
        return ck_entersub_args_list(entersubop);      /* no arguments */
    }
    cvop = OpSIBLING(aop);
    if (OpHAS_SIBLING(cvop)) {
        return ck_entersub_args_list(entersubop);      /* more than one argument */
    }
    if (!is_scalar_op(aop)) {
        return ck_entersub_args_list(entersubop);      /* something that could be a list */
    }

    OpMORESIB_set(pushop, cvop);
    OpLASTSIB_set(aop, NULL);
    newop = newUNOP(OP_CUSTOM, 0, op_contextualize(aop, G_SCALAR));
    newop->op_ppaddr = pp;
    newop->op_targ = pad_alloc(OP_CUSTOM, SVs_PADTMP);
    op_free(entersubop);
    return newop;
}

static OP* ck_uri_escape(pTHX_ OP* o, GV* namegv, SV* ckobj)
{
    PERL_UNUSED_ARG(namegv);
    PERL_UNUSED_ARG(ckobj);
    return ck_one_arg(aTHX_ o, pp_uri_escape);
}

static OP* ck_uri_escape_utf8(pTHX_ OP* o, GV* namegv, SV* ckobj)
{
    PERL_UNUSED_ARG(namegv);
    PERL_UNUSED_ARG(ckobj);
    return ck_one_arg(aTHX_ o, pp_uri_escape_utf8);
}

static OP* ck_uri_unescape(pTHX_ OP* o, GV* namegv, SV* ckobj)
{
    PERL_UNUSED_ARG(namegv);
    PERL_UNUSED_ARG(ckobj);
    return ck_one_arg(aTHX_ o, pp_uri_unescape);
}

static void setup_op(pTHX_ const char* sub, const char* desc,
                     XOP* xop, Perl_ppaddr_t pp, Perl_call_checker ck)
{
    CV* cv = get_cv(sub, 0);
    XopENTRY_set(xop, xop_name, sub + sizeof("URI::XSEscape::") - 1);
    XopENTRY_set(xop, xop_desc, desc);
    XopENTRY_set(xop, xop_class, OA_UNOP);
    Perl_custom_op_register(aTHX_ pp, xop);
    if (cv) {
        cv_set_call_checker(cv, ck, &PL_sv_undef);
    }
}

MODULE = URI::XSEscape        PACKAGE = URI::XSEscape
PROTOTYPES: DISABLE

BOOT:
    setup_op(aTHX_ "URI::XSEscape::uri_escape", "URI escape",
             &xop_uri_escape, pp_uri_escape, ck_uri_escape);
    setup_op(aTHX_ "URI::XSEscape::uri_escape_utf8", "URI escape UTF-8",
             &xop_uri_escape_utf8, pp_uri_escape_utf8, ck_uri_escape_utf8);
    setup_op(aTHX_ "URI::XSEscape::uri_unescape", "URI unescape",
             &xop_uri_unescape, pp_uri_unescape, ck_uri_unescape);

#################################################################

# These are the general case: any number of arguments, called as a method,
# through a reference, etc.

void
uri_escape(...)
  PREINIT:
    dXSTARG;
    SV* string;
  PPCODE:
    if (items == 0) {
        XSRETURN_UNDEF;
    }
    if (items > 2) {
        croak("uri_escape called with too many arguments");
    }
    string = ST(0);
    SvGETMAGIC(string);
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (items == 2) {
        SvGETMAGIC(ST(1));
        if (SvOK(ST(1))) {
            /* patterns have the semantics of URI::Escape, we leave them to it */
            FORWARD_PATTERN("URI::XSEscape::_orig_escape", string, ST(1));
            return;
        }
    }
    if (string == TARG) {
        string = sv_mortalcopy(string);
    }
    do_escape(aTHX_ TARG, string);
    ST(0) = TARG;
    XSRETURN(1);

void
uri_escape_utf8(...)
  PREINIT:
    dXSTARG;
    SV* string;
  PPCODE:
    if (items == 0) {
        XSRETURN_UNDEF;
    }
    if (items > 2) {
        croak("uri_escape_utf8 called with too many arguments");
    }
    string = ST(0);
    SvGETMAGIC(string);
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (items == 2) {
        SvGETMAGIC(ST(1));
        if (SvOK(ST(1))) {
            FORWARD_PATTERN("URI::XSEscape::_orig_escape_utf8", string, ST(1));
            return;
        }
    }
    if (string == TARG) {
        string = sv_mortalcopy(string);
    }
    do_escape_utf8(aTHX_ TARG, string);
    ST(0) = TARG;
    XSRETURN(1);

void
uri_unescape(...)
  PREINIT:
    dXSTARG;
    SV* string;
  PPCODE:
    if (items == 0) {
        XSRETURN_UNDEF;
    }
    if (items > 1 && GIMME_V == G_LIST) {
        /* unescaping a list, like URI::Escape does */
        FORWARD_ARGS("URI::XSEscape::_orig_unescape", G_LIST);
    } else {
        string = ST(0);
        SvGETMAGIC(string);
        if (!SvOK(string)) {
            XSRETURN_UNDEF;
        }
        if (string == TARG) {
            string = sv_mortalcopy(string);
        }
        do_unescape(aTHX_ TARG, string);
        ST(0) = TARG;
        XSRETURN(1);
    }
