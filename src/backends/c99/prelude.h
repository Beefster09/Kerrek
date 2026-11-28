#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

typedef union {
	struct {
		char data[15];
		char len;
	} small;
	struct {
		const char *data;
		size_t length;
	} big;
} KString;

typedef struct {
	void *data;
	size_t length;
	size_t capacity;
} KDynArray;

#define KView(N) typedef struct { \
	void *data; \
	size_t lengths[N]; \
	size_t strides[N]; \
} KView##N

KView(1);
KView(2);
KView(3);
KView(4);
KView(5);
KView(6);
KView(7);
KView(8);
KView(9);
KView(10);
KView(11);
KView(12);
KView(13);
KView(14);
KView(15);
KView(16);

#undef KView
#define KView(N) KView##N

typedef struct {
	void *data;
	uint8_t *used_slots;
	size_t used_count;
	size_t table_size;
} KMap;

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

#ifdef __SIZEOF_INT128__
	typedef unsigned __int128 KUInt128;
	typedef signed __int128 KInt128;
#else
	typedef UNSUPPORTED_TYPE KUInt128;
	typedef UNSUPPORTED_TYPE KInt128;
	#pragma message("128-bit ints are not supported by this C compiler")
#endif

#ifdef HAS_BITINT
	typedef _BitInt(256) KInt256;
#elif defined(__int256)
	typedef __int256 KInt256;
#else
	typedef UNSUPPORTED_TYPE KInt256;
	#pragma message("256-bit ints are not supported by this C compiler")
#endif


KString krk_runtime_executable;
KView1 krk_runtime_argv;
KMap krk_runtime_environ;
