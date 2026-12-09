#ifndef SMC_H
#define SMC_H
#include <stdint.h>
/// Reads a numeric SMC key (flt/ui8/ui16/ui32/sp78...). Sets *ok to 1 on success.
/// The connection is shared, so calls must be serialized (one thread at a time).
double smc_read_number(const char *key, int *ok);
#endif
