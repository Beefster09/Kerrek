package parser

import "../../common"
import "../../common/exact"
import "../ast"
import "../diagnostics"


_type_expr :: proc(ps: ^Parser_State, allow_generics := false) -> ast.Type_Expression {
	typ: ast.Type_Expression
	tok, has_tok := _peek(ps)
	if !has_tok {
		_error_here(ps, "expected a type here")
		return nil
	}

	switch tok.what {
	case Punctuation.Dollar:
		if template, ok := _match(ps, Punctuation.Dollar, M.Identifier); ok {
			generic := new(ast.Generic_Type)
			generic^ = {
				span = common.merge_spans(template[0].span, template[1].span),
				name = _name(template[1]),
			}
			typ = generic
		}
		if !allow_generics {
			_error_here(ps, "generic types are not allowed here")
		}

	case Punctuation.Caret, Keyword.Owned, Keyword.Shared, Keyword.Weak:
		typ = _pointer_type(ps)

	case Punctuation.LSquare:
		typ = _array_type(ps)

	case Keyword.Map:
		panic("TODO: maps")

	case Punctuation.Question:
		question, _ := _pop(ps)
		inner := _type_expr(ps, allow_generics)
		if inner != nil {
			optional := new(ast.Optional_Type)
			optional^ = {
				span = common.merge_spans(question.span, ast.span(inner)),
				base = inner,
			}
			typ = optional
		} else {
			_error_here(ps, "expected a type expression after the optional specifier")
		}

	case Punctuation.LParen:
		lparen, _ := _pop(ps)
		typ = _type_expr(ps, allow_generics)
		if typ != nil {
			if rparen, ok := _match(ps, Punctuation.RParen); ok {
				_set_type_span(typ, common.merge_spans(lparen.span, rparen[0].span))
			} else {
				_error_here(ps, "parenthesized type expression was not closed")
			}
		} else {
			_error_here(ps, "expected a type expression inside the parentheses")
		}

	case:
		typ = _type_atom(ps)
	}

	if typ == nil {
		_error_here(ps, "expected a type here")
		return nil
	}

	tags := make([dynamic]ast.Qualified_Name)
	for _just_match(ps, Punctuation.Tilde) {
		tag, ok := _qualname(ps)
		if !ok {
			_error_here(ps, "expected a tag name here")
			return nil
		}
		append(&tags, tag)
	}

	if len(tags) > 0 {
		tagged := new(ast.Type_With_Tags)
		tagged^ = {
			span = common.merge_spans(ast.span(typ), tags[len(tags) - 1].span),
			base = typ,
			tags = tags[:],
		}
		typ = tagged
	}

	return typ
}


_type_atom :: proc(ps: ^Parser_State) -> ast.Type_Expression {
	qualname, ok := _qualname(ps)
	if !ok {
		return nil
	}

	if tail, ok := _peek(ps); ok {
		switch tail.what {
		case Punctuation.LParen:
			args, span, ok := _arg_list(ps)
			if !ok {
				return nil
			}
			parametric := new(ast.Type_With_Args)
			parametric^ = {
				span = common.merge_spans(qualname.span, span),
				base = qualname,
				args = args,
			}
			return parametric
		}
	}

	simple := new(ast.Simple_Type)
	simple^ = {
		span = qualname.span,
		type = qualname,
	}
	return simple
}

_array_type :: proc(ps: ^Parser_State) -> ast.Type_Expression {
	lsq, _ := _match(ps, Punctuation.LSquare)
	assert(lsq != nil)

	tok := _pop(ps) or_else {}

	view_dims: ast.Expression
	view_ownership: common.Pointer_Ownership
	_implicit_one :: proc(ps: ^Parser_State, span: common.Span) -> ast.Expression {
		one := new(ast.Scalar_Literal_Expr)
		one^ = {
			span   = span,
			value  = exact.RAT_ONE,
			format = .Decimal_Integer,
		}
		return one
	}

	switch tok.what {
	case Punctuation.Hash:
		view_dims = _expr(ps)
		if view_dims == nil {
			_error_here(ps, "expected expression for view dimensions here")
			return nil
		}

		if _just_match(ps, Punctuation.Semicolon) {
			tok = _pop(ps) or_else {}
			switch tok.what {
			case Keyword.Owned:
				view_ownership = .Owned

			case Keyword.Shared:
				view_ownership = .Shared

			case Keyword.Weak:
				view_ownership = .Weak

			case:
				diag := _error_here(ps, "expected view ownership keyword here")
				diagnostics.suggest(diag, "define as owned, shared, or weak")
			}
		}
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

	case Punctuation.RSquare:
		view_dims = _implicit_one(ps, common.collapse_span(tok.span))
		view_ownership = .Borrow

	case Keyword.Owned:
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

		view_dims = _implicit_one(ps, common.collapse_span(tok.span))
		view_ownership = .Owned

	case Keyword.Shared:
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

		view_dims = _implicit_one(ps, common.collapse_span(tok.span))
		view_ownership = .Shared

	case Keyword.Weak:
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

		view_dims = _implicit_one(ps, common.collapse_span(tok.span))
		view_ownership = .Weak

	case Keyword.Dynamic:
		// CONSIDER: [*]type or [...]type for dynamic arrays
		// it's syntactically unambiguous and saves a keyword
		// but looks similar to slicing syntax and might be confusing
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

		elem := _type_expr(ps)
		if elem == nil {
			return nil
		}

		dyn_array := new(ast.Dynamic_Array_Type)
		dyn_array^ = {
			span = common.merge_spans(lsq[0].span, ast.span(elem)),
			elem = elem,
		}
		return dyn_array

	case:
		ps.cur_token -= 1
		dims, ok := _expr_list(ps, Punctuation.RSquare)
		if !ok {
			return nil
		}
		if !_just_match(ps, Punctuation.RSquare) {
			_error_here(ps, "expected ']' here")
			return nil
		}

		elem := _type_expr(ps)
		if elem == nil {
			return nil
		}

		static_array := new(ast.Static_Array_Type)
		static_array^ = {
			span  = common.merge_spans(lsq[0].span, ast.span(elem)),
			elem  = elem,
			shape = dims,
		}
		return static_array
	}

	// common view logic
	elem := _type_expr(ps)
	if elem == nil {
		return nil
	}

	view := new(ast.View_Type)
	view^ = {
		span       = common.merge_spans(lsq[0].span, ast.span(elem)),
		elem       = elem,
		dimensions = view_dims,
		ownership  = view_ownership,
	}
	return view
}

_pointer_type :: proc(ps: ^Parser_State) -> ast.Type_Expression {
	prefix, ok := _pop(ps)
	if !ok {
		return nil
	}

	ownership: common.Pointer_Ownership
	switch prefix.what {
	case Punctuation.Caret:
		ownership = .Borrow
	case Keyword.Owned:
		ownership = .Owned
	case Keyword.Shared:
		ownership = .Shared
	case Keyword.Weak:
		ownership = .Weak
	case:
		diagnostics.emit(.Syntax_Error, prefix.span, "invalid prefix of pointer type")
		return nil
	}

	to := _type_expr(ps)
	if to == nil {
		_error_here(ps, "type_expected_here")
		return nil
	}

	pointer := new(ast.Pointer_Type)
	pointer^ = {
		span      = common.merge_spans(prefix.span, ast.span(to)),
		to        = to,
		ownership = ownership,
	}
	return pointer
}


_type_span :: ast.type_span


_set_type_span :: proc "contextless" (typ: ast.Type_Expression, span: ast.Span) {
	switch node in typ {
	case ^ast.Simple_Type:
		node.span = span
	case ^ast.Type_With_Args:
		node.span = span
	case ^ast.Generic_Type:
		node.span = span
	case ^ast.Optional_Type:
		node.span = span
	case ^ast.Pointer_Type:
		node.span = span
	case ^ast.Static_Array_Type:
		node.span = span
	case ^ast.Dynamic_Array_Type:
		node.span = span
	case ^ast.View_Type:
		node.span = span
	case ^ast.Type_With_Tags:
		node.span = span
	case nil:
	}
}
