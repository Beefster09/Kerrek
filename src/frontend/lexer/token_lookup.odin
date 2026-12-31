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
_keywords_sorted: [len(KEYWORD_STRINGS)]_KW_Index_Entry
_KW_Index_Entry :: struct {
	str:   string,
	value: Keyword,
}

@(init)
_build_token_indexes :: proc "contextless" () {
	{
		i := 0
		for s, p in PUNCTUATION_STRINGS {
			_punctuation_index_sorted[i] = {s, p}
			i += 1
		}
	}
	{
		i := 0
		for s, k in KEYWORD_STRINGS {
			_keywords_sorted[i] = {s, k}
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
			return a.str > b.str
			// sort in reverse order so that the first match in a range is guaranteed to be the longest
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

	slice.sort_by(_keywords_sorted[:], proc(a, b: _KW_Index_Entry) -> bool {
		return a.str < b.str
	})
}
