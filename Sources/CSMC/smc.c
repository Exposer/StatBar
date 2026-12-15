#include "smc.h"
#include <IOKit/IOKitLib.h>
#include <pthread.h>
#include <string.h>

typedef struct { char major, minor, build, reserved; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key; SMCVers vers; SMCPLimit pLimitData; SMCKeyInfo keyInfo;
    uint8_t result, status, data8; uint32_t data32; uint8_t bytes[32];
} SMCKeyData;

static io_connect_t conn = 0;
// The shared connection and the in/out key-data exchange must not interleave across threads.
static pthread_mutex_t conn_lock = PTHREAD_MUTEX_INITIALIZER;

static uint32_t str2key(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8) | (uint32_t)(uint8_t)s[3];
}

static int smc_open(void) {
    if (conn) return 1;
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!s) return 0;
    kern_return_t r = IOServiceOpen(s, mach_task_self(), 0, &conn);
    IOObjectRelease(s);
    return r == KERN_SUCCESS;
}

static int smc_call(SMCKeyData *in, SMCKeyData *out) {
    if (!conn) return 0;
    size_t osz = sizeof(SMCKeyData);
    memset(out, 0, sizeof(SMCKeyData));
    kern_return_t kr = IOConnectCallStructMethod(conn, 2, in, sizeof(SMCKeyData), out, &osz);
    if (kr != KERN_SUCCESS) {
        // Sleep can invalidate the connection; reopen it once and retry.
        // (A non-zero out->result means "unknown key", which is a valid answer.)
        IOServiceClose(conn);
        conn = 0;
        if (!smc_open()) return 0;
        osz = sizeof(SMCKeyData);
        memset(out, 0, sizeof(SMCKeyData));
        kr = IOConnectCallStructMethod(conn, 2, in, sizeof(SMCKeyData), out, &osz);
    }
    return kr == KERN_SUCCESS && out->result == 0;
}

static double smc_read_number_locked(const char *key, int *ok) {
    *ok = 0;
    if (!smc_open()) return 0;
    SMCKeyData in, out;
    memset(&in, 0, sizeof in);
    in.key = str2key(key);
    in.data8 = 9; // read key info
    if (!smc_call(&in, &out)) return 0;
    uint32_t size = out.keyInfo.dataSize, type = out.keyInfo.dataType;
    // Only keys whose payload fits in the fixed 32-byte data field can be read safely.
    if (size == 0 || size > sizeof out.bytes) return 0;
    memset(&in, 0, sizeof in);
    in.key = str2key(key);
    in.keyInfo.dataSize = size;
    in.data8 = 5; // read bytes
    if (!smc_call(&in, &out)) return 0;
    *ok = 1;
    if (type == 0x666c7420 && size == 4) { float f; memcpy(&f, out.bytes, 4); return f; } // 'flt '
    if (type == 0x75693820 && size >= 1) return out.bytes[0];                             // 'ui8 '
    if (type == 0x75693136 && size >= 2) return (out.bytes[0] << 8) | out.bytes[1];      // 'ui16'
    if (type == 0x75693332 && size >= 4) return ((uint32_t)out.bytes[0] << 24) | (out.bytes[1] << 16) | (out.bytes[2] << 8) | out.bytes[3]; // 'ui32'
    if (type == 0x73703738 && size >= 2) return (int16_t)((out.bytes[0] << 8) | out.bytes[1]) / 256.0;   // 'sp78'
    *ok = 0;
    return 0;
}

double smc_read_number(const char *key, int *ok) {
    if (!ok) return 0;
    *ok = 0;
    // SMC keys are exactly four characters; anything else would be silently truncated by str2key.
    if (!key || strlen(key) != 4) return 0;
    pthread_mutex_lock(&conn_lock);
    double value = smc_read_number_locked(key, ok);
    pthread_mutex_unlock(&conn_lock);
    return value;
}
