#define PERL_NO_GET_CONTEXT     /* we want efficiency */
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"
#include "ppport.h"

/* #include <strings.h> */
#include "buffer.h"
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

/*
 * Get the bytes to escape, like URI::Escape does: a string with the UTF-8
 * flag on is downgraded, and it is an error if that is not possible.
 */
static const char* bytes_of(pTHX_ SV* sv, STRLEN* len)
{
    SV* copy;

    if (!SvUTF8(sv)) {
        return SvPV_const(sv, *len);
    }

    copy = sv_2mortal(newSVsv(sv));
    if (!sv_utf8_downgrade(copy, 1)) {
        STRLEN slen = 0;
        const U8* p = (const U8*) SvPV_const(sv, slen);
        const U8* end = p + slen;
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
 */
static const char* utf8_bytes_of(pTHX_ SV* sv, STRLEN* len)
{
    const char* str = SvPV_const(sv, *len);
    STRLEN i;

    if (SvUTF8(sv)) {
        return str;
    }
    for (i = 0; i < *len; ++i) {
        if ((unsigned char) str[i] & 0x80) {
            SV* copy = sv_2mortal(newSVsv(sv));
            return SvPVutf8(copy, *len);
        }
    }
    return str;
}

MODULE = URI::XSEscape        PACKAGE = URI::XSEscape
PROTOTYPES: DISABLE

#################################################################

void
uri_escape(SV* string, ...)
  PREINIT:
    Buffer answer;
    STRLEN slen = 0;
    const char* sstr = 0;
    Buffer sbuf;
  PPCODE:
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (SvROK(string)) {
        croak("uri_escape's mandatory first argument must be a string or number");
    }
    if (items > 2) {
        croak("uri_escape called with too many arguments");
    }
    if (items == 2 && SvOK(ST(1))) {
        /* patterns have the semantics of URI::Escape, we leave them to it */
        FORWARD_ARGS("URI::XSEscape::_escape_pattern", G_SCALAR);
    } else {
        sstr = bytes_of(aTHX_ string, &slen);
        buffer_wrap(&sbuf, sstr, slen);
        buffer_init(&answer, 0);
        uri_encode(&sbuf, slen, &answer);
        XPUSHs(sv_2mortal(newSVpvn(answer.data, answer.pos)));
        buffer_fini(&answer);
    }

void
uri_escape_utf8(SV* string, ...)
  PREINIT:
    Buffer answer;
    STRLEN slen = 0;
    const char* sstr = 0;
    Buffer sbuf;
  PPCODE:
    if (!SvOK(string)) {
        XSRETURN_UNDEF;
    }
    if (SvROK(string)) {
        croak("uri_escape_utf8's mandatory first argument must be a string or number");
    }
    if (items > 2) {
        croak("uri_escape called with too many arguments");
    }
    if (items == 2 && SvOK(ST(1))) {
        FORWARD_ARGS("URI::XSEscape::_escape_utf8_pattern", G_SCALAR);
    } else {
        sstr = utf8_bytes_of(aTHX_ string, &slen);
        buffer_wrap(&sbuf, sstr, slen);
        buffer_init(&answer, 0);
        uri_encode(&sbuf, slen, &answer);
        XPUSHs(sv_2mortal(newSVpvn(answer.data, answer.pos)));
        buffer_fini(&answer);
    }

void
uri_unescape(SV* string, ...)
  PREINIT:
    Buffer answer;
    STRLEN slen = 0;
    const char* sstr = 0;
    Buffer sbuf;
  PPCODE:
    if (items > 1 && GIMME_V == G_ARRAY) {
        /* unescaping a list, like URI::Escape does */
        FORWARD_ARGS("URI::XSEscape::_unescape_list", G_ARRAY);
    } else {
        if (!SvOK(string)) {
            XSRETURN_UNDEF;
        }
        if (SvROK(string)) {
            croak("uri_unescape's mandatory first argument must be a string");
        }
        sstr = SvPV_const(string, slen);
        buffer_wrap(&sbuf, sstr, slen);
        buffer_init(&answer, 0);
        uri_decode(&sbuf, slen, &answer);
        XPUSHs(sv_2mortal(newSVpvn(answer.data, answer.pos)));
        buffer_fini(&answer);
    }
