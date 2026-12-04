// predatorctl: control the RGB keyboard and fans of Acer Predator laptops on macOS
// through PredatorWMI.kext (bridge to the Acer gaming WMI method).
// Protocol from acer-wmi / facer (JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module).
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>

#define SET_GAMING_LED 2
#define GET_GAMING_LED 4
#define GET_GAMING_SYS_INFO 5
#define SET_GAMING_STATIC_LED 6
#define SET_GAMINGKBBL 20
#define GET_GAMINGKBBL 21

static io_connect_t conn;

static int open_bridge(void) {
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("PredatorWMIBridge"));
    if (!s) { fprintf(stderr, "PredatorWMI driver is not loaded\n"); return -1; }
    kern_return_t kr = IOServiceOpen(s, mach_task_self(), 0, &conn);
    IOObjectRelease(s);
    if (kr) { fprintf(stderr, "could not open driver (0x%x)\n", kr); return -1; }
    return 0;
}

static int wmi_sel(uint32_t sel, uint32_t method, const void *in, size_t len, uint64_t *out) {
    uint64_t sin = method, sout[3] = {0}; uint32_t n = 3;
    kern_return_t kr = IOConnectCallMethod(conn, sel, &sin, 1, in, len, sout, &n, NULL, NULL);
    if (kr || sout[2]) { fprintf(stderr, "WMI method %u failed (kr=0x%x acpi=0x%llx)\n", method, kr, sout[2]); return -1; }
    if (out) *out = sout[0];
    return 0;
}

/* selector 0 = gaming interface, 1 = battery interface (driver 1.3+) */
static int wmi(uint32_t method, const void *in, size_t len, uint64_t *out) { return wmi_sel(0, method, in, len, out); }

static void usage(void) {
    puts("usage:\n"
         "  predatorctl info                         read state (read-only)\n"
         "  predatorctl static R G B [zone 1-4|all] [brightness 0-100]\n"
         "  predatorctl effect MODE [speed 1-9] [brightness] [dir 1|2] [R G B]\n"
         "     modes: 1 breath, 2 neon, 3 wave, 4 shifting, 5 zoom\n"
         "  predatorctl zones R,G,B R,G,B R,G,B R,G,B [brightness]   one color per zone\n"
         "  predatorctl off\n"
         "  predatorctl sensors                       fan RPM and temperatures\n"
         "  predatorctl fans auto|max\n"
         "  predatorctl battery                       charge limit and calibration status\n"
         "  predatorctl battery limit on|off          stop charging at 80% (battery health mode)\n"
         "  predatorctl battery calibrate on|off      start/stop calibration (keep the adapter connected)\n"
         "\nCustom fan speeds and profiles are in the PredatorControl app: the driver returns the\n"
         "fans to automatic as soon as the program that set them exits.");
}

static int set_kbbl(int mode, int speed, int bright, int dir, int r, int g, int b) {
    uint8_t p[16] = {0};
    p[0] = mode; p[1] = speed; p[2] = bright; p[3] = (mode == 3) ? 8 : 0;
    p[4] = dir; p[5] = r; p[6] = g; p[7] = b; p[9] = 1;
    return wmi(SET_GAMINGKBBL, p, 16, NULL);
}

static int set_zone(int z, int r, int g, int b) {
    uint64_t v = 0; uint8_t *p = (uint8_t *)&v;
    p[0] = 1 << (z - 1); p[1] = r; p[2] = g; p[3] = b;
    return wmi(SET_GAMING_STATIC_LED, &v, 8, NULL);
}

static int run(int argc, char **argv) {
    const char *cmd = argv[1];
    if (!strcmp(cmd, "zones") && argc >= 6) {
        wmi(SET_GAMING_LED, &(uint64_t){8ULL | (15ULL << 40)}, 8, NULL);
        for (int z = 1; z <= 4; z++) {
            int r, g, b;
            if (sscanf(argv[1 + z], "%d,%d,%d", &r, &g, &b) != 3) { usage(); return 1; }
            if (set_zone(z, r, g, b)) return 1;
        }
        return set_kbbl(0, 0, argc >= 7 ? atoi(argv[6]) : 100, 0, 0, 0, 0) ? 1 : 0;
    }
    if (!strcmp(cmd, "info")) {
        uint64_t v, zero = 0;
        if (!wmi(GET_GAMING_SYS_INFO, &zero, 8, &v)) printf("sys_info:      0x%016llx\n", v);
        uint32_t in4 = 1;
        if (!wmi(GET_GAMINGKBBL, &in4, 4, &v)) printf("kbbl (get 21): 0x%016llx\n", v);
        uint64_t q = 1;
        if (!wmi(GET_GAMING_LED, &q, 8, &v)) printf("gaming_led:    0x%016llx\n", v);
        return 0;
    }
    if (!strcmp(cmd, "static") && argc >= 5) {
        int r = atoi(argv[2]), g = atoi(argv[3]), b = atoi(argv[4]);
        int bright = argc >= 7 ? atoi(argv[6]) : 100;
        int z0 = 1, z1 = 4;
        if (argc >= 6 && strcmp(argv[5], "all")) z0 = z1 = atoi(argv[5]);
        if (z0 < 1 || z1 > 4) { usage(); return 1; }
        // enable the 4 zones (as the Linux driver does on init)
        wmi(SET_GAMING_LED, &(uint64_t){8ULL | (15ULL << 40)}, 8, NULL);
        for (int z = z0; z <= z1; z++)
            if (set_zone(z, r, g, b)) return 1;
        return set_kbbl(0, 0, bright, 0, 0, 0, 0) ? 1 : 0;
    }
    if (!strcmp(cmd, "effect") && argc >= 3) {
        int mode = atoi(argv[2]);
        int speed = argc > 3 ? atoi(argv[3]) : 4, bright = argc > 4 ? atoi(argv[4]) : 100;
        int dir = argc > 5 ? atoi(argv[5]) : 1;
        int r = argc > 8 ? atoi(argv[6]) : 0, g = argc > 8 ? atoi(argv[7]) : 0, b = argc > 8 ? atoi(argv[8]) : 0;
        if (mode < 1 || mode > 5) { usage(); return 1; }
        return set_kbbl(mode, speed, bright, dir, r, g, b) ? 1 : 0;
    }
    if (!strcmp(cmd, "sensors")) {
        uint64_t v;
        uint64_t q[4] = {0x0201, 0x0601, 0x0101, 0x0301};
        const char *name[4] = {"CPU fan", "GPU fan", "CPU temp", "System temp"};
        for (int i = 0; i < 4; i++)
            if (!wmi(GET_GAMING_SYS_INFO, &q[i], 8, &v))
                printf(i < 2 ? "%-12s %llu RPM\n" : "%-12s %llu C\n", name[i], i < 2 ? (v >> 8) & 0x1fff : (v >> 8) & 0xff);
        return 0;
    }
    if (!strcmp(cmd, "fans") && argc >= 3) {
        int max = !strcmp(argv[2], "max");
        if (!max && strcmp(argv[2], "auto")) { usage(); return 1; }
        uint64_t v = 0x0F | (uint64_t)(max ? 0xAA : 0x55) << 16;
        if (wmi(14, &v, 8, NULL)) return 1;
        uint64_t led = max ? 0x10001 : 0x1;
        return wmi(SET_GAMING_LED, &led, 8, NULL) ? 1 : 0;
    }
    if (!strcmp(cmd, "battery")) {
        if (argc == 2) {
            uint8_t in[4] = {1, 1, 0, 0}; uint64_t v;
            if (wmi_sel(1, 20, in, 4, &v)) return 1;
            int list = v & 0xff;
            printf("charge limit (80%%): %s\n", !(list & 1) ? "not supported" : ((v >> 24) & 0xff) ? "on" : "off");
            printf("calibration:        %s\n", !(list & 2) ? "not supported" : ((v >> 32) & 0xff) ? "running" : "off");
            return 0;
        }
        if (argc >= 4 && (!strcmp(argv[2], "limit") || !strcmp(argv[2], "calibrate"))) {
            int on = !strcmp(argv[3], "on");
            if (!on && strcmp(argv[3], "off")) { usage(); return 1; }
            uint8_t in[8] = {1, !strcmp(argv[2], "limit") ? 1 : 2, (uint8_t)on, 0, 0, 0, 0, 0};
            return wmi_sel(1, 21, in, 8, NULL) ? 1 : 0;
        }
        usage(); return 1;
    }
    if (!strcmp(cmd, "off")) return set_kbbl(0, 0, 0, 0, 0, 0, 0) ? 1 : 0;
    usage();
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(); return 1; }
    if (open_bridge()) return 1;
    return run(argc, argv);
}
