#include <stdio.h>
#include <string.h>
#include "uri.h"

/*
 * The next file is generated automatically with program "encode".
 */
#include "uri_tables.h"

#define SET_ENCODE_VALUE(var, pos, flag) \
    do { \
        if (flag) { \
            sprintf(var[pos], "%%%02X", pos); \
        } else { \
            var[pos][0] = 0; \
        } \
    } while (0)

static void fill_matrix(const Buffer* escape, char matrix[256][4]);

size_t uri_encode_size(const char* src, size_t length)
{
    size_t s = 0;
    size_t extra = 0;

    for (s = 0; s < length; ++s) {
        if (uri_encode_tbl[(unsigned char) src[s]]) {
            extra += 2;
        }
    }
    return length + extra;
}

size_t uri_encode_raw(const char* src, size_t length, char* tgt)
{
    size_t s = 0;
    size_t t = 0;

    for (s = 0; s < length; ++s) {
        const char* v = uri_encode_tbl[(unsigned char) src[s]];

        /* if current source character doesn't need to be encoded,
           just copy it to target */
        if (!v) {
            tgt[t++] = src[s];
            continue;
        }

        /* copy encoded character from our table: we used up 3 characters
         * (%XY) in target and 1 character from source */
        memcpy(tgt + t, v, 3);
        t += 3;
    }
    return t;
}

size_t uri_decode_raw(const char* src, size_t length, char* tgt)
{
    size_t s = 0;
    size_t t = 0;

    while (s < length) {
        if (src[s] == '%' && (length - s) >= 3) {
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
        tgt[t++] = src[s++];
    }
    return t;
}

size_t uri_decode_utf8_raw(const char* src, size_t length, char* tgt)
{
    size_t s = 0;
    size_t t = 0;

    while (s < length) {
        if (src[s] == '%' && (length - s) >= 3) {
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
        tgt[t++] = src[s++];
    }
    return t;
}

Buffer* uri_decode(Buffer* src, int length,
                   Buffer* tgt)
{
    if (length < 0) {
        length = src->size;
    }

    /* check and maybe increase space in target */
    buffer_ensure_unused(tgt, length);

    tgt->pos += (unsigned int) uri_decode_raw(src->data + src->pos, length,
                                              tgt->data + tgt->pos);
    src->pos += length;

    /* null-terminate target and return src as was left */
    buffer_terminate(tgt);
    return src;
}

Buffer* uri_encode(Buffer* src, int length,
                   Buffer* tgt)
{
    if (length < 0) {
        length = src->size;
    }

    /* check and maybe increase space in target */
    buffer_ensure_unused(tgt, 3 * length);

    tgt->pos += (unsigned int) uri_encode_raw(src->data + src->pos, length,
                                              tgt->data + tgt->pos);
    src->pos += length;

    /* null-terminate target and return src as was left */
    buffer_terminate(tgt);
    return src;
}

Buffer* uri_encode_matrix(Buffer* src, int length,
                          Buffer* escape,
                          Buffer* tgt)
{
    int s = src->pos;
    int t = tgt->pos;
    char uri_encode_tbl[256][4];

    if (length < 0) {
        length = src->size;
    }

    /* check and maybe increase space in target */
    buffer_ensure_unused(tgt, 3 * length);

    fill_matrix(escape, uri_encode_tbl);

    while (s < (src->pos + length)) {
        unsigned char u = (unsigned char) src->data[s];
        char* v = uri_encode_tbl[(int)u];

        /* if current source character doesn't need to be encoded,
           just copy it to target*/
        if (!v[0]) {
            tgt->data[t++] = src->data[s++];
            continue;
        }

        /* copy encoded character from our table */
        memcpy(tgt->data + t, v, 3);

        /* we used up 3 characters (%XY) in target
         * and 1 character from source */
        t += 3;
        ++s;
    }

    /* null-terminate target and return src as was left */
    src->pos = s;
    tgt->pos = t;
    buffer_terminate(tgt);
    return src;
}

static void fill_matrix(const Buffer* escape, char matrix[256][4])
{
    /*
    * Table has a 0 if that character doesn't need to be encoded;
    * otherwise it has a string with the character encoded in hex digits.
    */
    int pos = 0;
    int flag = 0;
    int beg = escape->pos;
    if (escape->data[beg] == '^') {
        flag = 1;
        ++beg;
    }
    /* printf("Using flag %d, beg %d, size %d\n", flag, beg, escape->size); */

    /* Set default values and flip flag */
    for (pos = 0; pos < 256; ++pos) {
        SET_ENCODE_VALUE(matrix, pos, flag);
    }
    flag = !flag;

    for (pos = beg; pos < escape->size; ++pos) {
        int p = 0;
        if (escape->data[pos] != '-' ||
            (pos == beg || pos == (escape->size - 1))) {
            /* printf("Found char %c\n", escape->data[pos]); */
            int p = escape->data[pos];
            SET_ENCODE_VALUE(matrix, p, flag);
            continue;
        }
        /* printf("Found range %c %c\n", escape->data[pos-1] + 1, escape->data[pos+1]); */
        for (p = escape->data[pos-1] + 1; p <= escape->data[pos+1]; ++p) {
            SET_ENCODE_VALUE(matrix, p, flag);
        }
        ++pos; /* need to skip over the '-' and the next character */
    }
}
