package parser

import "core:fmt"
import "core:sort"

import "../../common"
import "../ast"
import "../diagnostics"
import "../lexer"


_expr :: proc(ps: ^Parser_State) -> ast.Expression {
	expr := _unary_expr(ps)
	if expr == nil {
		return nil
	}

	expr = _binop_expr(ps, expr)
	if expr == nil {
		return nil
	}

	for {
		if _just_match(ps, Keyword.Reinterpret, Keyword.Unit, Keyword.As) {
			to_unit := _compound_unit(ps)
			if to_unit == nil {
				_error_here(ps, "expected a target unit for unit reinterpretation")
				return nil
			}
			reinterpret := new(ast.Unit_Reinterpret_Expr)
			reinterpret^ = {
				span     = common.merge_spans(ast.span(expr), to_unit.span),
				expr     = expr,
				new_unit = to_unit,
			}
			expr = reinterpret
			continue
		}

		if _just_match(ps, Keyword.As) {
			to_type := _type_expr(ps)
			if to_type == nil {
				_error_here(ps, "expected a target type for cast expression")
				return nil
			}
			cast_expr := new(ast.Cast_Expr)
			cast_expr^ = {
				span = common.merge_spans(ast.span(expr), ast.span(to_type)),
				expr = expr,
				to   = to_type,
			}
			expr = cast_expr
			continue
		}

		if _just_match(ps, Keyword.Recover) {
			on_fail_span: common.Span
			on_fail: type_of(ast.Recover_Expr{}.on_fail)
			if _would_match(ps, Punctuation.LCurly) {
				block := _block(ps)
				if block == nil {
					return nil
				}
				on_fail = block
				on_fail_span = block.span
			} else {
				alt := _expr(ps)
				if alt == nil {
					_error_here(ps, "expected an expression here")
					return nil
				}
				on_fail = alt
				on_fail_span = ast.span(alt)
			}

			recovery := new(ast.Recover_Expr)
			recovery^ = {
				span    = common.merge_spans(ast.span(expr), on_fail_span),
				expr    = expr,
				on_fail = on_fail,
			}
			continue
		}

		break
	}

	return expr
}


_unary_expr :: proc(ps: ^Parser_State) -> ast.Expression {
	op_tok, has_op := _peek(ps)
	if !has_op {
		return nil
	}
	op, has_unary_op := _unary_op(op_tok)
	if !has_unary_op {
		return _expr_atom(ps)
	}

	ps.cur_token += 1
	expr := _unary_expr(ps)
	if expr == nil {
		return nil
	}
	expr = _binop_expr(ps, expr, UNOP_PRECEDENCE[op])
	if expr == nil {
		return nil
	}

	unary := new(ast.Unary_Expr)
	unary^ = {
		span = common.merge_spans(op_tok.span, ast.expression_span(expr)),
		op   = op,
		expr = expr,
	}
	return unary
}


_expr_atom :: proc(ps: ^Parser_State) -> ast.Expression {
	atom: ast.Expression

	if lparen, ok := _match(ps, Punctuation.LParen); ok {
		inner := _expr(ps)
		if inner == nil {
			_error_here(ps, "expected an expression inside the parentheses")
			return nil
		}
		if rparen, ok := _match(ps, Punctuation.RParen); ok {
			_set_expression_span(inner, common.merge_spans(lparen[0].span, rparen[0].span))
			atom = inner
		} else {
			_error_at(ps, lparen[0].span, "parenthesized expression was not closed")
			return nil
		}
	} else if ident, ok := _match1(ps, Identifier); ok {
		name_expr := new(ast.Name_Expr)
		name_expr^ = {
			span = ident.span,
			name = _name(ident),
		}
		atom = name_expr
	} else if _would_match_any(
		ps,
		Keyword.Owned,
		Keyword.Shared,
		Keyword.Weak,
		Keyword.Map,
		Punctuation.Caret,
		Punctuation.LSquare,
		Punctuation.Question,
	) {
		type := _type_expr(ps)
		if type == nil {
			_error_here(ps, "incomplete type")
			return nil
		}
		if _would_match(ps, Punctuation.LCurly) {
			atom = _aggregate_expr(ps, type)
		} else {
			atom = type
		}
	} else if _would_match(ps, Punctuation.LCurly) {
		atom = _aggregate_expr(ps)
	} else if _would_match(ps, Punctuation.LDSquare) {
		atom = _block(ps)
	} else {
		atom = _literal_expr(ps)
	}

	if atom == nil {
		return nil
	}

	suffixes: for {
		tok, ok := _peek(ps)
		switch tok.what {
		case Punctuation.Dot:
			ps.cur_token += 1
			field_name, ok := _name(ps)
			if !ok {
				return nil
			}
			field_expr := new(ast.Field_Access_Expr)
			field_expr^ = {
				span  = common.merge_spans(ast.span(atom), field_name.span),
				base  = atom,
				field = field_name,
			}
			atom = field_expr

		case Punctuation.Caret:
			ps.cur_token += 1
			deref_expr := new(ast.Dereference_Expr)
			deref_expr^ = {
				span = common.merge_spans(ast.span(atom), tok.span),
				expr = atom,
			}
			atom = deref_expr

		case Punctuation.LParen:
			args, span, ok := _arg_list(ps)
			if !ok {
				return nil
			}

			callish_expr := new(ast.Callish_Expr)
			callish_expr^ = {
				span   = common.merge_spans(ast.span(atom), span),
				callee = atom,
				args   = args,
			}
			atom = callish_expr

		case Punctuation.LSquare:
			ps.cur_token += 1

			args := make([dynamic]ast.Index_Argument)
			for !_would_match(ps, Punctuation.RSquare) {
				arg := _index_argument(ps)
				if arg == nil {
					return nil
				}
				append(&args, arg)

				if !_just_match(ps, Punctuation.Comma) {
					break
				}
			}

			rs, rs_ok := _match(ps, Punctuation.RSquare)
			if !rs_ok {
				_error_here(ps, "expected ']' here")
				return nil
			}

			index_expr := new(ast.Index_Expr)
			index_expr^ = {
				span       = common.merge_spans(ast.span(atom), rs[0].span),
				collection = atom,
				args       = args[:],
			}
			atom = index_expr

		case Punctuation.LCurly:
			atom := _aggregate_expr(ps, atom)

		case:
			break suffixes
		}
	}

	return atom
}


_arg_list :: proc(ps: ^Parser_State) -> ([]ast.Argument, common.Span, bool) {
	lparen, lp_ok := _match(ps, Punctuation.LParen)
	if !lp_ok {
		return nil, {}, false
	}

	args := make([dynamic]ast.Argument)
	for (_peek(ps) or_else {}).what != Punctuation.RParen {
		name: Maybe(ast.Name)
		if m, ok := _match(ps, M.Identifier, Punctuation.Assign); ok {
			name = _name(m[0])
		}

		expr := _expr(ps)
		if expr == nil {
			_error_here(ps, "expected an expression here")
			return nil, {}, false
		}

		span := ast.expression_span(expr)
		if n, ok := name.?; ok {
			span = common.merge_spans(n.span, span)
		}

		append(&args, ast.Argument{span, name, expr})

		if !_just_match(ps, Punctuation.Comma) {
			if !_would_match(ps, Punctuation.RParen) {
				_error_here(ps, "expected argument list to be closed")
				return nil, {}, false
			}
		}
	}
	rparen, rp_ok := _match(ps, Punctuation.RParen)
	assert(rp_ok)
	shrink(&args)

	return args[:], common.merge_spans(lparen[0].span, rparen[0].span), true
}


_expr_list :: proc(ps: ^Parser_State, end: union {
		Punctuation,
		Keyword,
		Directive,
	}) -> ([]ast.Expression, bool) {
	exprs := make([dynamic]ast.Expression)
	for !_would_match(ps, end) {
		expr := _expr(ps)
		if expr == nil {
			_error_here(ps, "expected an expression here")
			return nil, false
		}
		append(&exprs, expr)

		if !_just_match(ps, Punctuation.Comma) {
			break
		}
	}
	shrink(&exprs)

	return exprs[:], true
}


_index_argument :: proc(ps: ^Parser_State) -> ast.Index_Argument {
	if m, ok := _match(ps, Punctuation.Star); ok {
		spread := new(ast.Dimension_Spread)
		spread.span = m[0].span
		return spread
	}

	start, end, step: ast.Expression
	is_slice := false

	first, last: common.Span

	if !_would_match_any(ps, Punctuation.DDot, Keyword.By) {
		start = _expr(ps)
		if start == nil {
			_error_here(ps, "expected an expression here (before ..)")
			return nil
		}
		first = ast.span(start)
		last = ast.span(start)
	}

	if ddot, ok := _match(ps, Punctuation.DDot); ok {
		is_slice = true
		if !_would_match_any(ps, Punctuation.Comma, Punctuation.RSquare, Keyword.By) {
			end = _expr(ps)
			if end == nil {
				_error_here(ps, "expected an expression here (after ..)")
				return nil
			}
			if start == nil {
				first = ddot[0].span
			}
			last = ast.span(start)
		} else {
			if start == nil {
				first = ddot[0].span
			}
			last = ddot[0].span
		}
	}

	if kw, ok := _match(ps, Keyword.By); ok {
		is_slice = true
		step = _expr(ps)
		if step == nil {
			_error_here(ps, "expected an expression here (after step)")
			return nil
		}
		if start == nil && end == nil {
			first = kw[0].span
		}
		last = ast.span(step)
	}

	if is_slice {
		slice := new(ast.Index_Slice)
		slice^ = {
			span  = common.merge_spans(first, last),
			start = start,
			end   = end,
			step  = step,
		}
		return slice
	} else {
		assert(start != nil)
		return start
	}
}

_aggregate_expr :: proc(ps: ^Parser_State, type: ast.Expression = nil) -> ^ast.Aggregate_Expr {
	lb, has_lb := _match(ps, Punctuation.LCurly)
	if !has_lb {
		return nil
	}

	elements := make([dynamic]ast.Aggregate_Element)

	for !_would_match(ps, Punctuation.RCurly) {
		if m, ok := _match(ps, M.Identifier, Punctuation.Assign); ok {
			value := _expr(ps)
			if value == nil {
				_error_here(ps, "expected a value expression here")
				return nil
			}
			field_elem := new(ast.Field_Aggregate_Element)
			field_elem^ = {
				span  = common.merge_spans(m[0].span, ast.span(value)),
				field = _name(m[0]),
				value = value,
			}
			append(&elements, field_elem)
		} else {
			key_possibly := _expr(ps)
			if key_possibly == nil {
				_error_here(ps, "expected an aggregate element here")
				return nil
			}

			if _would_match(ps, Punctuation.Assign) {
				diag := _error_at(
					ps,
					ast.span(key_possibly),
					"only plain identifiers are allowed to the left of the '=' in a field aggregate element",
				)
				if diag != nil {
					diagnostics.suggest(
						diag,
						"perhaps you meant to denote a mapping element with '=>' instead?",
					)
				}
				return nil
			}

			if _just_match(ps, Punctuation.FatArrow) {
				value := _expr(ps)
				if value == nil {
					_error_here(ps, "expected a value expression here")
				}

				mapping_element := new(ast.Mapping_Aggregate_Element)
				mapping_element^ = {
					span  = common.merge_spans(ast.span(key_possibly), ast.span(value)),
					key   = key_possibly,
					value = value,
				}
				append(&elements, mapping_element)
			} else {
				append(&elements, key_possibly)
			}
		}

		if !_just_match(ps, Punctuation.Comma) {
			break
		}
	}

	rb, has_rb := _match(ps, Punctuation.RCurly)
	if !has_rb {
		_error_here(ps, "expected '}' to end aggregate expression here")
		return nil
	}

	shrink(&elements)

	agg := new(ast.Aggregate_Expr)
	agg^ = {
		span     = common.merge_spans(lb[0].span, rb[0].span),
		type     = type,
		elements = elements[:],
	}
	return agg
}


_literal_expr :: proc(ps: ^Parser_State) -> ast.Expression {
	tok, ok := _peek(ps)
	if !ok {
		return nil
	}

	#partial switch value in tok.what {
	case Numeric:
		ps.cur_token += 1
		unit := _compound_unit(ps)
		literal := new(ast.Scalar_Literal_Expr)
		literal^ = {
			span   = common.merge_spans(tok.span, unit.span) if unit != nil else tok.span,
			value  = value.value,
			format = value.format,
			digits = value.digits,
			scale  = value.precision,
			unit   = unit,
		}
		return literal

	case String:
		ps.cur_token += 1
		literal := new(ast.Simple_Literal_Expr)
		literal^ = {
			span  = tok.span,
			value = value.value,
		}
		return literal

	case Rune:
		ps.cur_token += 1
		literal := new(ast.Simple_Literal_Expr)
		literal^ = {
			span  = tok.span,
			value = value.codepoint,
		}
		return literal

	case Keyword:
		#partial switch value {
		case .True:
			ps.cur_token += 1
			literal := new(ast.Simple_Literal_Expr)
			literal^ = {
				span  = tok.span,
				value = true,
			}
			return literal
		case .False:
			ps.cur_token += 1
			literal := new(ast.Simple_Literal_Expr)
			literal^ = {
				span  = tok.span,
				value = false,
			}
			return literal
		case .Nil:
			ps.cur_token += 1
			literal := new(ast.Simple_Literal_Expr)
			literal^ = {
				span  = tok.span,
				value = common.Untyped_Nil{},
			}
			return literal
		case .Zero:
			ps.cur_token += 1
			if lparen, lp_ok := _match(ps, Punctuation.LParen); lp_ok {
				type := _type_expr(ps)
				if type == nil {
					_error_here(ps, "expected a type here")
				}
				rparen, rp_ok := _match(ps, Punctuation.RParen)
				if !rp_ok {
					_error_here(ps, "expected ')' here")
					return nil
				}
				literal := new(ast.Typed_Zero_Expr)
				literal^ = {
					span = common.merge_spans(tok.span, rparen[0].span),
					type = type,
				}
				return literal
			} else {
				literal := new(ast.Simple_Literal_Expr)
				literal^ = {
					span  = tok.span,
					value = common.Untyped_Zero{},
				}
				return literal
			}
		case .Placeholder:
			ps.cur_token += 1
			placeholder := new(ast.Placeholder_Expr)
			placeholder.span = tok.span
			return placeholder
		case:
			return nil
		}
	}

	return nil
}


_binop_expr :: proc(
	ps: ^Parser_State,
	lhs: ast.Expression,
	min_precedence := 0,
	allow_aggregate := true,
) -> ast.Expression {
	result := lhs
	for {
		lookahead, has_op1 := _peek(ps, 0, 2)
		if !has_op1 {
			return result
		}
		op, has_binary_op := _binary_op(lookahead[0])
		if !has_binary_op || lookahead[1].what == Punctuation.Assign {
			return result
		}
		op_tok1 := lookahead[0]
		prec1 := BINOPS_PRECEDENCE[op].prec
		if prec1 < min_precedence {
			return result
		}

		ps.cur_token += 1
		rhs := _unary_expr(ps)
		if rhs == nil {
			_error_here(ps, "expected a sub-expression here")
			return nil
		}

		for {
			op_tok2, has_op2 := _peek(ps)
			if !has_op2 {
				break
			}
			op2, has_binary_op2 := _binary_op(op_tok2)
			if !has_binary_op2 {
				break
			}
			info2 := BINOPS_PRECEDENCE[op2]
			if info2.associativity == .None && info2.prec == prec1 {
				_error_at(
					ps,
					op_tok2.span,
					"operators %s and %s are not associative",
					_operator_string(op_tok1),
					_operator_string(op_tok2),
				)
				return nil
			}
			if !(info2.prec > prec1 || info2.associativity == .Right && info2.prec == prec1) {
				break
			}
			rhs = _binop_expr(ps, rhs, prec1 + (1 if info2.prec > prec1 else 0))
			if rhs == nil {
				return nil
			}
		}

		binop := new(ast.Binop_Expr)
		binop^ = {
			span = common.merge_spans(ast.span(result), ast.span(rhs)),
			op   = op,
			lhs  = result,
			rhs  = rhs,
		}
		result = binop
	}
}


_unary_op :: proc "contextless" (tok: lexer.Token) -> (common.Unary_Op, bool) {
	#partial switch what in tok.what {
	case Punctuation:
		op := PUNCT_UNOP[what]
		return op, op != common.Unary_Op(0)
	case Keyword:
		op := KW_UNOP[what]
		return op, op != common.Unary_Op(0)
	case:
		return common.Unary_Op(0), false
	}
}


_binary_op :: proc "contextless" (tok: lexer.Token) -> (common.Binary_Op, bool) {
	#partial switch what in tok.what {
	case Punctuation:
		op := PUNCT_BINOP[what]
		return op, op != common.Binary_Op(0)
	case Keyword:
		op := KW_BINOP[what]
		return op, op != common.Binary_Op(0)
	case:
		return common.Binary_Op(0), false
	}
}


_operator_string :: proc(tok: lexer.Token) -> string {
	#partial switch what in tok.what {
	case Punctuation:
		return lexer.PUNCTUATION_STRINGS[what]
	case Keyword:
		return lexer.KEYWORD_STRINGS[what]
	case:
		return fmt.tprintf("%v", what)
	}
}

_set_expression_span :: proc "contextless" (expr: ast.Expression, span: ast.Span) {
	switch node in expr {
	case ^ast.Name_Expr:
		node.span = span
	case ^ast.Placeholder_Expr:
		node.span = span
	case ^ast.Field_Access_Expr:
		node.span = span
	case ^ast.Scalar_Literal_Expr:
		node.span = span
	case ^ast.Simple_Literal_Expr:
		node.span = span
	case ^ast.Typed_Zero_Expr:
		node.span = span
	case ^ast.Implicit_Enum_Expr:
		node.span = span
	case ^ast.Move_Expr:
		node.span = span
	case ^ast.Binop_Expr:
		node.span = span
	case ^ast.Unary_Expr:
		node.span = span
	case ^ast.Address_Of_Expr:
		node.span = span
	case ^ast.Dereference_Expr:
		node.span = span
	case ^ast.Cast_Expr:
		node.span = span
	case ^ast.Unit_Conversion_Expr:
		node.span = span
	case ^ast.Unit_Reinterpret_Expr:
		node.span = span
	case ^ast.Index_Expr:
		node.span = span
	case ^ast.Callish_Expr:
		node.span = span
	case ^ast.Aggregate_Expr:
		node.span = span
	case ^ast.Recover_Expr:
		node.span = span
	case ^ast.Block:
		node.span = span
	case ast.Type_Expression:
		_set_type_span(node, span)
	case nil:
	}
}
