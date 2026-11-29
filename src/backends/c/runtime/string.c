// prelude already included; this is inline

const uint8_t KSTR_MAX_SHORT_SIZE = 15;
const KStringFlags KSTR_FLAGS_LONG = 1 << 28;
const KStringFlags KSTR_FLAGS_OWNERSHIP_MASK = 0x3;
const KStringFlags KSTR_FLAGS_OWNED = 1 << 0;
const KStringFlags KSTR_FLAGS_SHARED = 2 << 0;
const KStringFlags KSTR_FLAGS_BORROWED = 3 << 0;


KString kstr_from_cstring(const char* cstr) {
	KString kstr = {};

	int len = strlen(cstr);
	if (len <= KSTR_MAX_SHORT_SIZE) {
		memcpy(&kstr, cstr, len);
		kstr.small.size = len;
	}
	else {
		char* buf = krc_new(len);
		memcpy(buf, cstr, len);
		kstr.big.data = buf;
		kstr.big.size = len;
		kstr.big.flags = KSTR_FLAGS_LONG | KSTR_FLAGS_SHARED;
	}

	return kstr;
}

int kstr_len(KString kstr) {
	if (kstr.small.size <= KSTR_MAX_SHORT_SIZE) {
		return kstr.small.size;
	}
	else {
		return kstr.big.size;
	}
}
