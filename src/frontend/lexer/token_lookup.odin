package lexer

import "base:runtime"
import "core:slice"

_punct_first_char: [256]struct {
	start, end: u16,
}
_punctuation_index_sorted: [len(PUNCTUATION_STRINGS)]struct {
	str:   string,
	punct: Punctuation,
}

@(init)
_build_punct_index :: proc "contextless" () {
	{
		i := 0
		for s, p in PUNCTUATION_STRINGS {
			_punctuation_index_sorted[i] = {s, p}
			i += 1
		}
	}
	context = runtime.Context {
		allocator      = runtime.nil_allocator(),
		temp_allocator = runtime.nil_allocator(),
	}
	slice.sort_by(
		_punctuation_index_sorted[:],
		proc(a, b: type_of(_punctuation_index_sorted[0])) -> bool {
			return a.str < b.str
		},
	)
	for p, i in _punctuation_index_sorted {
		c := p.str[0]
		entry := &_punct_first_char[c]
		if entry.end == 0 {
			entry.start = u16(i)
		}
		entry.end = u16(i + 1)
	}
}
