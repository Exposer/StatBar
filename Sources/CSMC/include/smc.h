#ifndef SMC_H
#define SMC_H
#include <stdint.h>
/// Reads a numeric SMC key (flt/ui8/ui16/ui32/sp78...). Sets *ok to 1 on success.
/// Thread-safe: calls are serialized internally. Keys must be exactly four characters.
double smc_read_number(const char *key, int *ok);
#endif
