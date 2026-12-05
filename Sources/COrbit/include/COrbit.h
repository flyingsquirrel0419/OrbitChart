#ifndef CORBIT_H
#define CORBIT_H
#include <stddef.h>
#include <stdint.h>
int orbit_inflate(const uint8_t *src, size_t in_size, uint8_t *dst, size_t out_size);
uint32_t orbit_crc(const uint8_t *src, size_t len);
int orbit_vorbis_to_wav(const char *src, const char *dst);
#endif
