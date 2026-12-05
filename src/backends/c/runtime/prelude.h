#include <math.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef const void UNSUPPORTED_TYPE;

#if defined(__has_extension)
	#if __has_extension(__builtin_bit_int)
		#define HAS_BITINT 1
	#endif
#elif defined(__BITINT_MAXWIDTH__)
	#define HAS_BITINT 1
#endif

#ifdef FLT16_MAX
	typedef _Float16 KReal16;
#else
	typedef UNSUPPORTED_TYPE KReal16;
	#pragma message("float16 is not supported by this C compiler")
#endif

#ifdef HAS_BITINT
	typedef _BitInt(256) KInt256;
	#define KDecimalBacking KInt256
#elif defined(__int256)
	typedef __int256 KInt256;
	#define KDecimalBacking KInt256
#else
	typedef UNSUPPORTED_TYPE KInt256;
	#pragma message("256-bit ints are not supported by this C compiler")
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

typedef _Atomic size_t KRefCount;
void* krc_new(size_t size);
bool krc_inc(volatile void* data);
bool krc_dec(volatile void* data);
