#include <stddef.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <math.h>
#include <string.h>

typedef const void UNSUPPORTED_TYPE;

#ifdef FLT16_MAX
	typedef _Float16 KReal16;
#else
	typedef UNSUPPORTED_TYPE KReal16;
	#pragma message("float16 is not supported by this C compiler")
#endif

#ifdef __SIZEOF_INT128__
	typedef unsigned __int128 KUInt128;
	typedef signed __int128 KInt128;
	#ifndef KDecimalBacking
	#define KDecimalBacking KInt128
	#endif
#else
	typedef UNSUPPORTED_TYPE KUInt128;
	typedef UNSUPPORTED_TYPE KInt128;
	#pragma message("128-bit ints are not supported by this C compiler")
#endif

#ifndef KDecimalBacking
#define KDecimalBacking int64_t
#endif

#define KSTR_BORROWED (0ULL << 62)
#define KSTR_OWNED    (1ULL << 62)
#define KSTR_SHARED   (2ULL << 62)
#define KSTR_STATIC   (3ULL << 62)
// #define KSTR(s) {s, (sizeof(s) - 1) | KSTR_STATIC}
#define KSTR(s) ((krk_s24){s, (sizeof(s) - 1)})
