#include <cstdio>
#include <cstdlib>
#include <string>

#include "Vtaylor_soc.h"
#include "verilated.h"

namespace {

int divisor = 8;
constexpr unsigned long kByteGap = 3200000;
constexpr unsigned long kQuietCycles = 2000;
constexpr unsigned long kCycleLimit = 400000000;

struct Receiver {
    int phase = -1;
    int timer = 0;
    int bit = 0;
    unsigned value = 0;
    std::string text;

    void sample(int line) {
        if (phase < 0) {
            if (!line) {
                phase = 0;
                timer = divisor / 2;
                bit = 0;
                value = 0;
            }
            return;
        }
        if (--timer > 0) return;
        timer = divisor;
        if (bit >= 1 && bit <= 8) value |= (unsigned)line << (bit - 1);
        if (bit == 9) {
            text.push_back((char)value);
            phase = -1;
            return;
        }
        bit++;
    }
};

struct Sender {
    std::string bytes;
    size_t next = 0;
    unsigned long wait = kByteGap;
    int bit = -1;
    int timer = 0;
    int line = 1;

    void step() {
        if (bit < 0) {
            line = 1;
            if (next < bytes.size() && --wait == 0) {
                bit = 0;
                timer = divisor;
            }
            return;
        }
        unsigned frame = 0x200u | ((unsigned char)bytes[next] << 1);
        line = (frame >> bit) & 1;
        if (--timer == 0) {
            timer = divisor;
            if (++bit == 10) {
                bit = -1;
                next++;
                wait = kByteGap;
            }
        }
    }
};

}

int main(int argc, char **argv) {
    Vtaylor_soc soc;
    Receiver receiver;
    Sender sender;
    if (argc > 1) sender.bytes = argv[1];
    if (argc > 2) divisor = atoi(argv[2]);
    sender.timer = divisor;
    soc.uart_rx = 1;
    soc.hold = 0;
    unsigned long quiet = 0;
    for (unsigned long cycle = 0; cycle < kCycleLimit; cycle++) {
        sender.step();
        soc.uart_rx = sender.line;
        soc.clk = 0;
        soc.eval();
        soc.clk = 1;
        soc.eval();
        receiver.sample(soc.uart_tx);
        bool running = (soc.led & 1) == 0;
        quiet = !running && receiver.phase < 0 && soc.uart_tx ? quiet + 1 : 0;
        if (quiet > kQuietCycles) {
            fwrite(receiver.text.data(), 1, receiver.text.size(), stdout);
            unsigned led = ~soc.led & 0x3f;
            return led & 2 ? 0 : 100 + (int)(led >> 3);
        }
    }
    fprintf(stderr, "soc: did not stop\n");
    return 1;
}
