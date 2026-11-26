#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>

typedef struct {
	const char *data;
	size_t length;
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
