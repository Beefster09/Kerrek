package parser

import "../../common"
import "../ast"
import "../diagnostics"
import "../lexer"

_name :: proc {
	_name_here,
	_name_from_typed_token,
	_name_from_untyped_token,
}

_name_here :: proc(ps: ^Parser_State) -> (ast.Name, bool) {
	if tok, ok := _match_typed(ps, Identifier); ok {
		return {tok.span, tok.what}, true
	}

	_error_here(ps, "expected a name here")
	return {}, false
}

_name_from_typed_token :: proc(from: _Typed_Token(Identifier)) -> (ast.Name, bool) #optional_ok {
	return {from.span, from.what}, true
}

_name_from_untyped_token :: proc(from: lexer.Token) -> (ast.Name, bool) #optional_ok {
	if id, ok := from.what.(Identifier); ok {
		return {from.span, id}, true
	}

	diagnostics.emit(.Syntax_Error, from.span, "expected a name here")
	return {}, true
}

_qualname :: proc(ps: ^Parser_State, required := false) -> (ast.Qualified_Name, bool) {
	path := make([dynamic]ast.Name)

	if q, ok := _match_typed(ps, Identifier); ok {
		append(&path, _name(q))

		for m in _match(ps, Punctuation.Dot, M.Identifier) {
			append(&path, _name(m[1]))
		}

		return {common.merge_spans(path[0].span, path[len(path) - 1].span), path[:]}, true
	} else {
		if required {
			_error_here(ps, "expected a qualified name here")
		}
		return {}, false
	}

}
