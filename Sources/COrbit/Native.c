#include "COrbit.h"
#include <limits.h>
#include <stdio.h>
#include <zlib.h>
#include "stb_vorbis.inc"

int orbit_inflate(const uint8_t *src, size_t in_size, uint8_t *dst, size_t out_size) {
    if (in_size > UINT_MAX || out_size > UINT_MAX || !in_size || !out_size) return 0;
    z_stream s = {0};
    s.next_in=(Bytef *)src; s.avail_in=(uInt)in_size;
    s.next_out=dst; s.avail_out=(uInt)out_size;
    if (inflateInit2(&s,-MAX_WBITS)!=Z_OK) return 0;
    int ok=inflate(&s,Z_FINISH)==Z_STREAM_END && s.total_out==out_size && s.total_in==in_size;
    inflateEnd(&s);
    return ok;
}
uint32_t orbit_crc(const uint8_t *src, size_t len) {
    return (uint32_t)crc32(0,src,(uInt)len);
}
static void le(uint8_t *out, uint32_t v, size_t n) {
    for (size_t i=0;i<n;i++) {out[i]=(uint8_t)v;v>>=8;}
}
int orbit_vorbis_to_wav(const char *src,const char *dst) {
    int error=0,ok=0;
    stb_vorbis *v=stb_vorbis_open_filename(src,&error,NULL);
    if (!v) return 0;
    stb_vorbis_info i=stb_vorbis_get_info(v);
    if (i.channels<1||i.channels>2||i.sample_rate<8000||i.sample_rate>96000) {
        stb_vorbis_close(v); return 0;
    }
    uint32_t cap=1200u*i.sample_rate;
    unsigned int estimated=stb_vorbis_stream_length_in_samples(v);
    if (!estimated || estimated>cap) {stb_vorbis_close(v);return 0;}
    FILE *f=fopen(dst,"wb");
    if (!f) {stb_vorbis_close(v);return 0;}
    uint8_t header[44]={'R','I','F','F',0,0,0,0,'W','A','V','E','f','m','t',' ',16,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,16,0,'d','a','t','a',0,0,0,0};
    short block[4096];
    uint32_t samples=0;
    if (fwrite(header,1,sizeof header,f)!=sizeof header) goto finish;
    while (1) {
        int n=stb_vorbis_get_samples_short_interleaved(v,i.channels,block,4096);
        if (!n) break;
        if ((uint32_t)n>cap-samples||fwrite(block,sizeof(short),n*i.channels,f)!=(size_t)(n*i.channels)) goto finish;
        samples+=(uint32_t)n;
    }
    if (!samples || samples != estimated || stb_vorbis_get_error(v)!=VORBIS__no_error) goto finish;
    uint32_t bytes=samples*(uint32_t)i.channels*2u;
    le(header+4,bytes+36,4);le(header+22,i.channels,2);le(header+24,i.sample_rate,4);
    le(header+28,i.sample_rate*i.channels*2u,4);le(header+32,i.channels*2u,2);le(header+40,bytes,4);
    ok=fseek(f,0,SEEK_SET)==0 && fwrite(header,1,sizeof header,f)==sizeof header;
finish:
    stb_vorbis_close(v);
    if (fclose(f)!=0) ok=0;
    if (!ok) remove(dst);
    return ok;
}
