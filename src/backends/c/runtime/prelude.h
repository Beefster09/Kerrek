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

typedef struct KAnyDecimal {
	KDecimalBacking significand;
	uint8_t digits;
	int8_t scale;
} KAnyDecimal;

typedef struct KAny {
	void* data;
	uint64_t type;
} KAny;


typedef uint32_t KStringFlags;
typedef union {
	struct {
		char data[15];
		uint8_t size; // is big if > 15
	} small;
	struct {
		const char *data;
		uint32_t size;
		KStringFlags flags;
	} big;
} KString;

KString kstr_from_cstring(const char* cstr);
bool kstr_to_cstring_buf(char* cstr_buf, size_t buf_len, KString kstr);
int kstr_len(KString kstr);
bool kstr_substr(KString *dest, KString *src, size_t start, size_t len);
bool kstr_concat(KString *dest, KString *a, KString *b);

typedef struct {
	void *data;
	size_t length;
	size_t capacity;
} KDynArray;

typedef struct {
	void *data;
	size_t length;
	int64_t stride;
} KSlice;

#define KView(N) typedef struct { \
	void *data; \
	size_t lengths[N]; \
	int64_t strides[N]; \
} KView##N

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


KString krk_runtime_executable;
KView1 krk_runtime_argv;
KMap krk_runtime_environ;
