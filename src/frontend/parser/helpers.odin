package parser

import "base:intrinsics"
import "core:slice"

import "../../common"
import "../ast"
import "../diagnostics"
import "../lexer"

Punctuation :: lexer.Punctuation
Keyword :: lexer.Keyword
Identifier :: lexer.Identifier
Directive :: lexer.Directive
String :: lexer.String
Rune :: lexer.Rune
Numeric :: lexer.Numeric

Parser_State :: struct {
	tokens:      []lexer.Token,
	cur_token:   int,
	error_count: int,
}

_peek :: proc {
	_peek_one,
	_peek_many,
}

_peek_one :: proc "contextless" (ps: ^Parser_State, offset := 0) -> (lexer.Token, bool) {
	index := ps.cur_token + offset
	if 0 <= index && index < len(ps.tokens) {
		return ps.tokens[index], true
	}
	return {}, false
}

_peek_many :: proc "contextless" (
	ps: ^Parser_State,
	offset: int,
	count: int,
) -> (
	[]lexer.Token,
	bool,
) {
	index := ps.cur_token + offset
	if 0 <= index && index + count < len(ps.tokens) {
		return ps.tokens[index:index + count], true
	}
	return nil, false
}

_pop :: proc "contextless" (ps: ^Parser_State) -> (lexer.Token, bool) {
	if 0 <= ps.cur_token && ps.cur_token < len(ps.tokens) {
		result := ps.tokens[ps.cur_token]
		_advance(ps)
		return result, true
	}
	return {}, false
}

_advance :: proc "contextless" (ps: ^Parser_State, by: int = 1) {
	ps.cur_token += by
}

_Typed_Token :: struct(T: typeid) where intrinsics.type_is_variant_of(lexer.Token_Data, T) {
	span: common.Span,
	what: T,
}

_Match_Item :: union {
	Punctuation,
	Keyword,
	Directive,
	M,
}

@(private)
M :: enum {
	Identifier,
	String,
	Rune,
	Numeric,
}

_match :: proc(ps: ^Parser_State, expected: ..union {
		Punctuation,
		Keyword,
		Directive,
		M,
	}) -> ([]lexer.Token, bool) {

	for exp_union, i in expected {
		tok, exists := _peek(ps, i)
		if !exists {
			return nil, false
		}
		switch exp in exp_union {
		case M:
			switch exp {
			case .Identifier:
				if _, ok := tok.what.(Identifier); !ok {
					return nil, false
				}
			case .String:
				if _, ok := tok.what.(String); !ok {
					return nil, false
				}
			case .Rune:
				if _, ok := tok.what.(Rune); !ok {
					return nil, false
				}
			case .Numeric:
				if _, ok := tok.what.(Numeric); !ok {
					return nil, false
				}
			}
		case Punctuation:
			if tok.what != exp {
				return nil, false
			}
		case Keyword:
			if tok.what != exp {
				return nil, false
			}
		case Directive:
			if tok.what != exp {
				return nil, false
			}
		}
	}

	advance_by := len(expected)
	results := ps.tokens[ps.cur_token:ps.cur_token + advance_by]
	_advance(ps, advance_by)
	return results, true
}

_match_any :: proc(ps: ^Parser_State, possibilities: ..union {
		Punctuation,
		Keyword,
		Directive,
		M,
	}) -> (lexer.Token, bool) {
	if #force_inline _would_match_any(ps, ..possibilities) {
		result := ps.tokens[ps.cur_token]
		_advance(ps)
		return result, true
	} else {
		return {}, false
	}
}

_would_match :: proc(ps: ^Parser_State, expected: ..union {
		Punctuation,
		Keyword,
		Directive,
	}) -> bool {

	for exp_union, i in expected {
		tok, exists := _peek(ps, i)
		if !exists {
			return false
		}
		switch exp in exp_union {
		case Punctuation:
			if tok.what != exp {
				return false
			}
		case Keyword:
			if tok.what != exp {
				return false
			}
		case Directive:
			if tok.what != exp {
				return false
			}
		}
	}

	return true
}

_would_match_any :: proc(ps: ^Parser_State, possibilities: ..union {
		Punctuation,
		Keyword,
		Directive,
		M,
	}) -> bool {

	tok, exists := _peek(ps)
	if !exists {
		return false
	}

	for possibility in possibilities {
		switch poss in possibility {
		case Punctuation:
			if tok.what == poss {
				return true
			}
		case Keyword:
			if tok.what == poss {
				return true
			}
		case Directive:
			if tok.what == poss {
				return true
			}
		case M:
			switch poss {
			case .Identifier:
				if _, ok := tok.what.(Identifier); ok {
					return true
				}
			case .String:
				if _, ok := tok.what.(String); ok {
					return true
				}
			case .Rune:
				if _, ok := tok.what.(Rune); ok {
					return true
				}
			case .Numeric:
				if _, ok := tok.what.(Numeric); ok {
					return true
				}
			}
		}
	}

	return false
}

_just_match :: proc(ps: ^Parser_State, expected: ..union {
		Punctuation,
		Keyword,
		Directive,
	}) -> bool {
	if #force_inline _would_match(ps, ..expected) {
		ps.cur_token += len(expected)
		return true
	}
	return false
}

_match_typed :: proc(
	ps: ^Parser_State,
	$T: typeid,
) -> (
	_Typed_Token(T),
	bool,
) where intrinsics.type_is_variant_of(lexer.Token_Data, T) {
	if tok, exists := _peek(ps); exists {
		if what, is_type := tok.what.(T); is_type {
			_advance(ps)
			return {tok.span, what}, true
		}
	}
	return {}, false
}

_span_between :: proc(ps: ^Parser_State, bias: enum {
		Start,
		End,
	} = .Start) -> common.Span {
	prev_token, p_ok := _peek(ps, -1)
	next_token, n_ok := _peek(ps, 0)
	if !p_ok {
		if n_ok {
			return common.collapse_span(next_token.span)
		} else {
			panic("you're doing something horribly wrong if you see this")
		}
	}

	if n_ok && prev_token.span.end.line == next_token.span.start.line {
		return {
			file = prev_token.span.file,
			start = prev_token.span.end,
			end = next_token.span.start,
		}
	} else {
		if bias == .Start || !n_ok {
			return common.collapse_span_to_end(prev_token.span)
		} else {
			return common.collapse_span(next_token.span)
		}
	}
}

_end_of_statement :: proc(ps: ^Parser_State, _: ..struct{}, required := true) -> bool {
	if tok, ok := _peek(ps); ok && tok.what == Punctuation.Semicolon {
		_advance(ps)
		return true
	}

	if required {
		_error_before_here(ps, "expected ';' here")
	}

	return false
}

_bail_out :: proc "contextless" (ps: ^Parser_State) {
	ps.cur_token = len(ps.tokens)
}

_attach_annotations :: proc(
	to: ^$T,
	annotations: ^[dynamic]^ast.Annotation,
) where intrinsics.type_has_field(T, "annotations") {
	if annotations == nil || len(annotations^) == 0 {
		return
	}

	if to != nil {
		to.annotations = slice.clone(annotations^[:])
	} else {
		for anno in annotations^ {
			diagnostics.emit(.TBD, anno.span, "this annotation was not applied")
		}
	}

	clear(annotations)
}

_error_here :: proc(ps: ^Parser_State, format: string, args: ..any) -> ^diagnostics.Diagnostic {
	if ps.error_count > 0 {
		return nil
	}
	span: common.Span
	if tok, ok := _peek(ps); ok {
		span = tok.span
	} else if len(ps.tokens) > 0 {
		span = common.collapse_span_to_end(ps.tokens[len(ps.tokens) - 1].span)
	}
	ps.error_count += 1
	ps.cur_token = len(ps.tokens)
	return diagnostics.emit_with_default_level(.Syntax_Error, span, format, ..args)
}

_error_at :: proc(
	ps: ^Parser_State,
	span: common.Span,
	format: string,
	args: ..any,
) -> ^diagnostics.Diagnostic {
	if ps.error_count > 0 {
		return nil
	}
	ps.error_count += 1
	ps.cur_token = len(ps.tokens)
	return diagnostics.emit_with_default_level(.Syntax_Error, span, format, ..args)
}

_error_before_here :: proc(
	ps: ^Parser_State,
	format: string,
	args: ..any,
) -> ^diagnostics.Diagnostic {
	if ps.error_count > 0 {
		return nil
	}
	span: common.Span
	if len(ps.tokens) > 0 {
		span = common.collapse_span_to_end(ps.tokens[max(ps.cur_token - 1, 0)].span)
	}
	ps.error_count += 1
	ps.cur_token = len(ps.tokens)
	return diagnostics.emit_with_default_level(.Syntax_Error, span, format, ..args)
}
