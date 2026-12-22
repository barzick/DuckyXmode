// Minimal declarations of the zstd 1.5.7 decoder (zstddeclib.c, BSD licence).
#pragma once
#include <stddef.h>
size_t ZSTD_decompress(void *dst, size_t dstCapacity, const void *src, size_t compressedSize);
unsigned ZSTD_isError(size_t result);
size_t ZSTD_findFrameCompressedSize(const void *src, size_t srcSize);
unsigned long long ZSTD_decompressBound(const void *src, size_t srcSize);
