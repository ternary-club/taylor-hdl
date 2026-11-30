#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "ternary/ter.h"
#include "ternary/trit.h"

static unsigned long long to_bct(long long value, int trits) {
    unsigned long long out = 0;
    for (int i = 0; i < trits; i++) {
        long long r = ((value % 3) + 3) % 3;
        int digit = r == 2 ? -1 : (int)r;
        out |= (unsigned long long)(digit + 1) << (2 * i);
        value = (value - digit) / 3;
    }
    return out;
}

static unsigned tryte_bct(int16_t tryte) {
    return tryte == TC_INVALID_TRYTE ? 0x3ffffu : (unsigned)to_bct(tryte, TC_TRYTE);
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: ter2mem PROGRAM.ter OUT.hex DEPTH\n");
        return 2;
    }
    long long depth = atoll(argv[3]);
    FILE *f = fopen(argv[1], "rb");
    if (!f) {
        fprintf(stderr, "ter2mem: cannot read %s\n", argv[1]);
        return 1;
    }
    size_t capacity = 1 << 16, length = 0, got;
    uint8_t *bytes = malloc(capacity);
    while ((got = fread(bytes + length, 1, capacity - length, f)) > 0) {
        length += got;
        if (length == capacity) bytes = realloc(bytes, capacity *= 2);
    }
    fclose(f);
    tc_program program;
    tc_ter_status status = tc_ter_decode(bytes, length, &program);
    free(bytes);
    if (status != TC_TER_OK) {
        fprintf(stderr, "ter2mem: %s: %s\n", argv[1], tc_ter_status_text(status));
        return 1;
    }
    unsigned *image = malloc(sizeof *image * (size_t)depth);
    for (long long i = 0; i < depth; i++) image[i] = tryte_bct(0);
    long long limit = 0;
    for (size_t i = 0; i < program.count; i++) {
        const tc_segment *s = &program.segments[i];
        if (s->kind != TC_SEG_LOAD) continue;
        if (s->address < 0 || s->trytes > depth || s->address > depth - s->trytes) {
            fprintf(stderr, "ter2mem: %s\n", tc_ter_status_text(TC_TER_DOES_NOT_FIT));
            return 1;
        }
        for (int64_t t = 0; t < s->trytes; t++) image[s->address + t] = tryte_bct(s->data[t]);
        if (s->address + s->trytes > limit) limit = s->address + s->trytes;
    }
    FILE *out = fopen(argv[2], "w");
    if (!out) {
        fprintf(stderr, "ter2mem: cannot write %s\n", argv[2]);
        return 1;
    }
    for (long long i = 0; i < depth; i++) fprintf(out, "%05x\n", image[i]);
    fclose(out);
    printf("ENTRY=%014llx STACK_LIMIT=%lld\n", to_bct(program.entry, 28), limit);
    tc_program_free(&program);
    free(image);
    return 0;
}
