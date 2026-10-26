#define PERL_NO_GET_CONTEXT     /* we want efficiency */
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"
#include "ppport.h"

#include "uri.h"

/*
 * Call a Perl sub in lib/URI/XSEscape.pm with exactly our own arguments;
 * its return values replace ours on the stack. Only to be used inside
 * PPCODE, and only for the rare cases that we do not handle in C.
 */
#define FORWARD_ARGS(name, gimme) \
    STMT_START { \
        I32 i_; \
        PUSHMARK(SP); \
        for (i_ = 0; i_ < items; ++i_) { \
            PUSHs(ST(i_)); \
        } \
        PUTBACK; \
        call_pv(name, gimme); \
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
            UV c = utf8_to_uvchr_buf(p, end, &clen);
            if (c > 0xFF) {
                croak("Can't escape \\x{%04" UVXf "}, try uri_escape_utf8() instead", c);
            }
            p += (clen ? clen : 1);
        }
        croak("Can't escape string, try uri_escape_utf8() instead");
    }
    return SvPV_const(copy, *len);
}

/*
 * Get the UTF-8 encoded bytes of a string, without modifying it.
 * Get magic must have been called already.
 */
static const char* utf8_bytes_of(pTHX_ SV* sv, STRLEN* len)
{
    SV* copy;
    const char* str = SvPV_nomg_const(sv, *len);

    if (SvUTF8(sv) || is_ascii(str, *len)) {
        return str;
    }

    copy = sv_newmortal();
    sv_setpvn(copy, str, *len);
    sv_utf8_upgrade(copy);
    return SvPV_const(copy, *len);
}

/*
 * The result is written directly into the target SV, which is either the
 * pad target of the calling op or a new mortal. It has to be sized exactly:
 * there is room for len bytes plus the NUL terminator.
 */
static char* prepare_target(pTHX_ SV* tgt, STRLEN len)
{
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
    char* out = prepare_target(aTHX_ tgt, want);
    STRLEN got = uri_encode_raw(src, slen, out);
    if (got != want) {
        croak("URI::XSEscape internal error: wrote %lu bytes instead of %lu",
              (unsigned long) got, (unsigned long) want);
    }
    finish_target(aTHX_ tgt, got);
}

/*
 * These take the argument after get magic and a check for undef; the
 * argument must not be the target.
 */
static void do_escape(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    if (SvROK(string)) {
        croak("uri_escape's mandatory first argument must be a string or number");
    }
    sstr = bytes_of(aTHX_ string, &slen);
    escape_to(aTHX_ tgt, sstr, slen);
}

static void do_escape_utf8(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    if (SvROK(string)) {
        croak("uri_escape_utf8's mandatory first argument must be a string or number");
    }
    sstr = utf8_bytes_of(aTHX_ string, &slen);
    escape_to(aTHX_ tgt, sstr, slen);
}

static void do_unescape(pTHX_ SV* tgt, SV* string)
{
    STRLEN slen = 0;
    const char* sstr;
    char* out;
    STRLEN got;
    if (SvROK(string)) {
        croak("uri_unescape's mandatory first argument must be a string");
    }
    sstr = SvPV_nomg_const(string, slen);
    out = prepare_target(aTHX_ tgt, slen);
    /* a string with characters, not bytes, gives a string with characters */
    got = SvUTF8(string) ? uri_decode_utf8_raw(sstr, slen, out)
                         : uri_decode_raw(sstr, slen, out);
    if (got > slen) {
        croak("URI::XSEscape internal error: wrote %lu bytes for %lu",
              (unsigned long) got, (unsigned long) slen);
    }
    finish_target(aTHX_ tgt, got);
    if (SvUTF8(string)) {
        SvUTF8_on(tgt);
    }
}

/*
 * Calls with a single argument, that is the usual case, are compiled to a
 * single op that does not need a sub call, nor arguments on the stack, nor
 * a new SV for the result. See ck_one_arg below.
 */
#define DEFINE_PP(name, func) \
    static OP* name(pTHX) \
    { \
        dSP; \
        dTARGET; \
        SV* sv = TOPs; \
        SvGETMAGIC(sv); \
        if (!SvOK(sv)) { \
            SETs(&PL_sv_undef); \
        } else { \
            if (sv == TARG) { \
                sv = sv_mortalcopy(sv); \
            } \
            func(aTHX_ TARG, sv); \
            SETs(TARG); \
        } \
        RETURN; \
    }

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

    pushop = cUNOPx(entersubop)->op_first;
    if (!OpHAS_SIBLING(pushop)) {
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
        cv_set_call_checker(cv, ck, (SV*) cv);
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
uri_escape(SV* string, ...)
  PREINIT:
    dXSTARG;
  PPCODE:
    SvGETMAGIC(string);
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (items > 2) {
        croak("uri_escape called with too many arguments");
    }
    if (string == TARG) {
        string = sv_mortalcopy(string);
    }
    if (items == 2 && SvOK(ST(1))) {
        /* patterns have the semantics of URI::Escape, we leave them to it */
        FORWARD_ARGS("URI::XSEscape::_escape_pattern", G_SCALAR);
    } else {
        do_escape(aTHX_ TARG, string);
        XPUSHs(TARG);
    }

void
uri_escape_utf8(SV* string, ...)
  PREINIT:
    dXSTARG;
  PPCODE:
    SvGETMAGIC(string);
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (items > 2) {
        croak("uri_escape called with too many arguments");
    }
    if (string == TARG) {
        string = sv_mortalcopy(string);
    }
    if (items == 2 && SvOK(ST(1))) {
        FORWARD_ARGS("URI::XSEscape::_escape_utf8_pattern", G_SCALAR);
    } else {
        do_escape_utf8(aTHX_ TARG, string);
        XPUSHs(TARG);
    }

void
uri_unescape(SV* string, ...)
  PREINIT:
    dXSTARG;
  PPCODE:
    if (items > 1 && GIMME_V == G_ARRAY) {
        /* unescaping a list, like URI::Escape does */
        FORWARD_ARGS("URI::XSEscape::_unescape_list", G_ARRAY);
    } else {
        SvGETMAGIC(string);
        if (!SvOK(string)) {
            XSRETURN_UNDEF;
        }
        if (string == TARG) {
            string = sv_mortalcopy(string);
        }
        do_unescape(aTHX_ TARG, string);
        XPUSHs(TARG);
    }
