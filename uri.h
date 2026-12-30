#ifndef URI_H_
#define URI_H_

/*
 * Routines to URI encode and decode a string efficiently.
 */

#include <stddef.h>

#if defined(__GNUC__) && __GNUC__ >= 4
#  define URI_INTERNAL __attribute__((visibility("hidden")))
#else
#  define URI_INTERNAL
#endif

/*
 * Raw routines, working on plain memory (no NUL terminator needed,
 * no NUL terminator written). The caller owns all the memory:
 *
 * + uri_encode_size: how many bytes uri_encode_raw will write for this source,
 *   or (size_t) -1 if the result size would overflow size_t.
 * + uri_encode_raw: writes exactly uri_encode_size(src, length) bytes to tgt.
 * + uri_encode_latin1_utf8_size / _raw: like above, treating src bytes as
 *   Latin-1 characters converted to UTF-8 on the fly.
 * + uri_decode_raw: writes at most length bytes to tgt and returns how many.
 */
URI_INTERNAL size_t uri_encode_size(const char* src, size_t length);
URI_INTERNAL size_t uri_encode_raw(const char* src, size_t length, char* tgt);
URI_INTERNAL size_t uri_encode_latin1_utf8_size(const char* src, size_t length);
URI_INTERNAL size_t uri_encode_latin1_utf8_raw(const char* src, size_t length, char* tgt);
URI_INTERNAL size_t uri_decode_raw(const char* src, size_t length, char* tgt);
/*
 * Like uri_decode_raw, for source and target in UTF-8: a byte decoded from
 * %XY is a character (U+0000 ~ U+00FF), so it is written as UTF-8.
 */
URI_INTERNAL size_t uri_decode_utf8_raw(const char* src, size_t length, char* tgt);

#endif
