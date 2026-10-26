#ifndef URI_H_
#define URI_H_

/*
 * Routines to URI encode and decode a string efficiently.
 */

#include <stddef.h>
#include "buffer.h"

/*
 * Raw routines, working on plain memory (no Buffer, no NUL terminator needed,
 * no NUL terminator written). The caller owns all the memory:
 *
 * + uri_encode_size: how many bytes uri_encode_raw will write for this source.
 * + uri_encode_raw: writes exactly uri_encode_size(src, length) bytes to tgt.
 * + uri_decode_raw: writes at most length bytes to tgt and returns how many.
 */
size_t uri_encode_size(const char* src, size_t length);
size_t uri_encode_raw(const char* src, size_t length, char* tgt);
size_t uri_decode_raw(const char* src, size_t length, char* tgt);
/*
 * Like uri_decode_raw, for source and target in UTF-8: a byte decoded from
 * %XY is a character (U+0000 ~ U+00FF), so it is written as UTF-8.
 */
size_t uri_decode_utf8_raw(const char* src, size_t length, char* tgt);

Buffer* uri_decode(Buffer* src, int length,
                   Buffer* tgt);

Buffer* uri_encode(Buffer* src, int length,
                   Buffer* tgt);
Buffer* uri_encode_matrix(Buffer* src, int length,
                          Buffer* escape,
                          Buffer* tgt);

#endif
