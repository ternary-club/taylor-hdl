#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "Vtb_top.h"
#include "verilated.h"

extern "C" {
#include "ternary/isa.h"
#include "ternary/machine.h"
#include "ternary/ter.h"
#include "ternary/trit.h"
}

namespace {

constexpr int kDepth = 29000;
constexpr int kExitUsage = 120;
constexpr int kExitLoad = 121;
constexpr int kExitStatusCap = 99;
constexpr int kExitFaultBase = 100;
constexpr uint64_t kCyclesPerStep = 2000;

uint64_t bits(const uint32_t *words, int lo, int count) {
    uint64_t v = 0;
    for (int i = count - 1; i >= 0; i--) {
        int b = lo + i;
        v = (v << 1) | ((words[b / 32] >> (b % 32)) & 1u);
    }
    return v;
}

int64_t from_bct(const uint32_t *words, int lo, int trits) {
    int64_t v = 0;
    for (int i = trits - 1; i >= 0; i--) v = v * 3 + (int64_t)bits(words, lo + 2 * i, 2) - 1;
    return v;
}

int64_t from_bct(uint64_t pattern, int trits) {
    uint32_t words[2] = {(uint32_t)pattern, (uint32_t)(pattern >> 32)};
    return from_bct(words, 0, trits);
}

uint64_t to_bct(int64_t value, int trits) {
    uint64_t out = 0;
    for (int i = 0; i < trits; i++) {
        int64_t r = ((value % 3) + 3) % 3;
        int digit = r == 2 ? -1 : (int)r;
        out |= (uint64_t)(digit + 1) << (2 * i);
        value = (value - digit) / 3;
    }
    return out;
}

uint32_t tryte_bct(int16_t tryte) { return tryte == TC_INVALID_TRYTE ? 0x3ffffu : (uint32_t)to_bct(tryte, TC_TRYTE); }

struct Host {
    FILE *events = nullptr;
    std::vector<int64_t> input;
    size_t next_input = 0;

    static void on_event(void *ctx, const tc_event *e) {
        FILE *events = static_cast<Host *>(ctx)->events;
        if (events)
            fprintf(events, "{\"service\":%lld,\"a\":%lld,\"b\":%lld,\"c\":%lld,\"result\":%lld,\"error\":%lld}\n",
                    (long long)e->service, (long long)e->a, (long long)e->b, (long long)e->c, (long long)e->result,
                    (long long)e->error);
    }

    static int on_read(void *ctx, int64_t *value) {
        Host *host = static_cast<Host *>(ctx);
        if (host->next_input >= host->input.size()) return -1;
        *value = host->input[host->next_input++];
        return 0;
    }

    static void on_write(void *, const char *text, size_t length) { fwrite(text, 1, length, stdout); }

    void service(int64_t service, int64_t a, int64_t b, int64_t c, int64_t steps, int64_t &result, int64_t &error) {
        tc_machine m = {};
        m.regs[0] = a;
        m.regs[1] = b;
        m.regs[2] = c;
        m.steps = steps;
        m.mode = TC_RUNNING;
        m.host = tc_host{this, on_event, on_read, on_read, on_write, nullptr, nullptr, nullptr, nullptr};
        tc_host_call(&m, service, 0);
        result = m.mode == TC_EXITED ? 0 : m.regs[0];
        error = m.mode == TC_EXITED ? 0 : m.regs[1];
    }
};

void tick(Vtb_top &top) {
    top.clk = 0;
    top.eval();
    top.clk = 1;
    top.eval();
}

uint8_t *read_file(const char *path, size_t *length) {
    FILE *f = fopen(path, "rb");
    if (!f) return nullptr;
    std::vector<uint8_t> data;
    uint8_t chunk[65536];
    size_t got;
    while ((got = fread(chunk, 1, sizeof chunk, f)) > 0) data.insert(data.end(), chunk, chunk + got);
    fclose(f);
    *length = data.size();
    uint8_t *out = (uint8_t *)malloc(data.size() + 1);
    memcpy(out, data.data(), data.size());
    return out;
}

int usage() {
    fprintf(stderr,
            "usage: taylor-hdl run PROGRAM.ter [--memory TRYTES] [--budget N] [--events FILE] [--dump FILE]\n"
            "                      [--input-values V,V,...]\n");
    return kExitUsage;
}

}

int main(int argc, char **argv) {
    if (argc < 3 || strcmp(argv[1], "run") != 0) return usage();
    int64_t memory = 6561, budget = 100000000;
    const char *events_path = nullptr, *dump_path = nullptr, *input_values = nullptr;
    for (int i = 3; i < argc; i++) {
        const char *a = argv[i];
        bool v = i + 1 < argc;
        if (v && strcmp(a, "--memory") == 0)
            memory = strtoll(argv[++i], nullptr, 10);
        else if (v && strcmp(a, "--budget") == 0)
            budget = strtoll(argv[++i], nullptr, 10);
        else if (v && strcmp(a, "--events") == 0)
            events_path = argv[++i];
        else if (v && strcmp(a, "--dump") == 0)
            dump_path = argv[++i];
        else if (v && strcmp(a, "--input-values") == 0)
            input_values = argv[++i];
        else
            return usage();
    }
    if (memory <= 0 || memory > kDepth) {
        fprintf(stderr, "taylor-hdl: memory must be 1 to %d trytes\n", kDepth);
        return kExitUsage;
    }
    size_t length = 0;
    uint8_t *bytes = read_file(argv[2], &length);
    if (!bytes) {
        fprintf(stderr, "taylor-hdl: cannot read %s\n", argv[2]);
        return kExitLoad;
    }
    tc_program program;
    tc_ter_status status = tc_ter_decode(bytes, length, &program);
    free(bytes);
    if (status == TC_TER_NEWER_VERSION) {
        fprintf(stderr, "taylor-hdl: fault VERSION\n");
        return kExitFaultBase + TC_FAULT_VERSION;
    }
    if (status != TC_TER_OK) {
        fprintf(stderr, "taylor-hdl: %s: %s\n", argv[2], tc_ter_status_text(status));
        return kExitLoad;
    }
    std::vector<uint32_t> image((size_t)memory, tryte_bct(0));
    int64_t limit = 0;
    for (size_t i = 0; i < program.count; i++) {
        const tc_segment *s = &program.segments[i];
        if (s->kind != TC_SEG_LOAD) continue;
        if (s->address < 0 || s->trytes > memory || s->address > memory - s->trytes) {
            fprintf(stderr, "taylor-hdl: %s\n", tc_ter_status_text(TC_TER_DOES_NOT_FIT));
            return kExitLoad;
        }
        for (int64_t t = 0; t < s->trytes; t++) image[(size_t)(s->address + t)] = tryte_bct(s->data[t]);
        if (s->address + s->trytes > limit) limit = s->address + s->trytes;
    }

    Host host;
    if (events_path && !(host.events = strcmp(events_path, "-") == 0 ? stderr : fopen(events_path, "w"))) {
        fprintf(stderr, "taylor-hdl: cannot write %s\n", events_path);
        return kExitUsage;
    }
    if (input_values) {
        for (const char *p = input_values; *p;) {
            bool negative = *p == '-';
            p += negative;
            if (*p < '0' || *p > '9') break;
            int64_t value = 0;
            while (*p >= '0' && *p <= '9') value = tc_wrap(value * 10 + (*p++ - '0'), TC_WORD);
            host.input.push_back(negative ? -value : value);
            if (*p == ',') p++;
        }
    }

    Vtb_top top;
    top.rst = 1;
    top.hc_ack = 0;
    top.load_we = 1;
    top.entry = to_bct(program.entry, 28);
    top.mem_size = (uint32_t)memory;
    top.stack_limit = (uint32_t)limit;
    top.budget = (uint64_t)budget;
    for (size_t a = 0; a < image.size(); a++) {
        top.load_addr = (uint32_t)a;
        top.load_data = image[a];
        tick(top);
    }
    top.load_we = 0;
    tick(top);
    top.rst = 0;
    tc_program_free(&program);

    uint64_t cycle_limit = ((uint64_t)budget + 1) * kCyclesPerStep;
    for (uint64_t cycle = 0; top.mode == 0; cycle++) {
        if (cycle > cycle_limit) {
            fprintf(stderr, "taylor-hdl: core did not stop within %llu cycles\n", (unsigned long long)cycle_limit);
            return kExitUsage;
        }
        if (top.hc_req && !top.hc_ack) {
            int64_t result, error;
            host.service(from_bct(top.hc_service, 27), from_bct(top.hc_a, 27), from_bct(top.hc_b, 27),
                         from_bct(top.hc_c, 27), (int64_t)top.steps, result, error);
            top.hc_result = to_bct(result, 27);
            top.hc_error = to_bct(error, 27);
            top.hc_ack = 1;
        } else {
            top.hc_ack = 0;
        }
        tick(top);
    }
    fflush(stdout);

    int mode = top.mode, fault = top.fault;
    int64_t exit_status = from_bct(top.exit_status, 27);
    if (dump_path) {
        FILE *d = strcmp(dump_path, "-") == 0 ? stderr : fopen(dump_path, "w");
        if (d) {
            fprintf(d, "{\"step\":%lld,\"ip\":%lld,\"sp\":%lld,\"regs\":[", (long long)top.steps,
                    (long long)from_bct(top.ip, 28), (long long)top.sp);
            for (int i = 0; i < 9; i++) fprintf(d, "%s%lld", i ? "," : "", (long long)from_bct(top.regs.data(), 54 * i, 27));
            fprintf(d, "],\"s\":%lld,\"c\":%lld,\"v\":%lld,\"mode\":\"%s\",\"fault\":%d,\"exitStatus\":%lld}\n",
                    (long long)from_bct(top.s_trit, 1), (long long)from_bct(top.c_trit, 1),
                    (long long)from_bct(top.v_trit, 1), mode == 1 ? "exit" : "fault", mode == 1 ? 0 : fault,
                    (long long)exit_status);
            if (d != stderr) fclose(d);
        }
    }
    if (host.events && host.events != stderr) fclose(host.events);
    if (mode == 2) {
        fprintf(stderr, "taylor-hdl: fault %s at ip %lld\n", tc_fault_names[fault], (long long)from_bct(top.ip, 28));
        return kExitFaultBase + fault;
    }
    return exit_status >= 0 && exit_status <= kExitStatusCap ? (int)exit_status : kExitStatusCap;
}
