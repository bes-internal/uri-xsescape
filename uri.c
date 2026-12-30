#include <string.h>
#include "uri.h"

/*
 * The next file is generated automatically with program "encode".
 */
#include "uri_tables.h"

size_t uri_encode_size(const char* src, size_t length)
{
    size_t s;
    size_t escaped = 0;

    for (s = 0; s < length; ++s) {
        escaped += uri_need_encode[(unsigned char) src[s]];
    }
    if (escaped > (((size_t) -1) - length) / 2) {
        return (size_t) -1;
    }
    return length + escaped * 2;
}

size_t uri_encode_raw(const char* src, size_t length, char* tgt)
{
    size_t s;
    size_t t = 0;

    for (s = 0; s < length; ++s) {
        unsigned char u = (unsigned char) src[s];
        const char* v = uri_encode_tbl[u];

        /* if current source character doesn't need to be encoded,
           just copy it to target */
        if (!v[0]) {
            tgt[t++] = (char) u;
            continue;
        }

        /* copy encoded character from our table: we used up 3 characters
         * (%XY) in target and 1 character from source */
        memcpy(tgt + t, v, 3);
        t += 3;
    }
    return t;
}

size_t uri_encode_latin1_utf8_size(const char* src, size_t length)
{
    size_t s;
    size_t total = 0;

    if (length <= ((size_t) -1) / 6) {
        for (s = 0; s < length; ++s) {
            unsigned char u = (unsigned char) src[s];
            total += (u >= 0x80) ? 6 : (size_t) (1 + 2 * uri_need_encode[u]);
        }
        return total;
    }

    for (s = 0; s < length; ++s) {
        unsigned char u = (unsigned char) src[s];
        size_t add = (u >= 0x80) ? 6 : (size_t) (1 + 2 * uri_need_encode[u]);
        if (add > ((size_t) -1) - total) {
            return (size_t) -1;
        }
        total += add;
    }
    return total;
}

size_t uri_encode_latin1_utf8_raw(const char* src, size_t length, char* tgt)
{
    size_t s;
    size_t t = 0;

    for (s = 0; s < length; ++s) {
        unsigned char u = (unsigned char) src[s];
        if (u < 0x80) {
            const char* v = uri_encode_tbl[u];
            if (!v[0]) {
                tgt[t++] = (char) u;
            } else {
                memcpy(tgt + t, v, 3);
                t += 3;
            }
        } else {
            memcpy(tgt + t, uri_encode_tbl[0xC0 | (u >> 6)], 3);
            memcpy(tgt + t + 3, uri_encode_tbl[0x80 | (u & 0x3F)], 3);
            t += 6;
        }
    }
    return t;
}

size_t uri_decode_raw(const char* src, size_t length, char* tgt)
{
    size_t s = 0;
    size_t t = 0;

    while (s < length) {
        char c = src[s];
        if (c == '%' && (length - s) >= 3) {
            unsigned char hi = uri_decode_tbl[(unsigned char) src[s+1]];
            unsigned char lo = uri_decode_tbl[(unsigned char) src[s+2]];
            if (((hi | lo) & 0xF0) == 0) {
                /* put a byte together from the next two hex digits;
                 * we used up 3 characters (%XY) from source */
                tgt[t++] = (char) MAKE_BYTE(hi, lo);
                s += 3;
                continue;
            }
        }
        tgt[t++] = c;
        ++s;
    }
    return t;
}

size_t uri_decode_utf8_raw(const char* src, size_t length, char* tgt)
{
    size_t s = 0;
    size_t t = 0;

    while (s < length) {
        char c = src[s];
        if (c == '%' && (length - s) >= 3) {
            unsigned char hi = uri_decode_tbl[(unsigned char) src[s+1]];
            unsigned char lo = uri_decode_tbl[(unsigned char) src[s+2]];
            if (((hi | lo) & 0xF0) == 0) {
                unsigned char b = (unsigned char) MAKE_BYTE(hi, lo);
                if (b < 0x80) {
                    tgt[t++] = (char) b;
                } else {
                    /* 3 characters in source, 2 bytes in target */
                    tgt[t++] = (char) (0xC0 | (b >> 6));
                    tgt[t++] = (char) (0x80 | (b & 0x3F));
                }
                s += 3;
                continue;
            }
        }
        tgt[t++] = c;
        ++s;
    }
    return t;
}
