package parser

import "../../common"
import "../ast"
import "../diagnostics"


_block :: proc(ps: ^Parser_State) -> ^ast.Block {
	begin, has_begin := _match(ps, Punctuation.LDSquare)
	if !has_begin {
		return nil
	}

	body := make([dynamic]ast.Statement)
	for !_would_match(ps, Punctuation.RSquare, Punctuation.RSquare) {
		stmt, ok := _statement(ps)
		if !ok {
			_error_here(ps, "expected a statement here")
			return nil
		}
		if stmt != nil {
			append(&body, stmt)
		}
	}

	end, has_end := _match(ps, Punctuation.RSquare, Punctuation.RSquare)
	if !has_end {
		diag := _error_here(ps, "block was not closed")
		if diag != nil {
			diagnostics.reference(diag, begin[0].span, "the current block was opened here")
		}
		return nil
	}; if end[0].span.end.offset != end[1].span.start.offset {
		diag := _error_at(ps, end[0].span, "the ']]' must be contiguous to close the block")
		return nil
	}

	block := new(ast.Block)
	block^ = {
		span = common.merge_spans(begin[0].span, end[1].span),
		body = body[:],
	}
	return block
}

_statement :: proc(ps: ^Parser_State) -> (ast.Statement, bool) {
	tok, ok := _peek(ps)
	if !ok {
		return nil, false
	}

	stmt: ast.Statement
	switch tok.what {
	case Punctuation.Semicolon:
		_advance(ps)
		diagnostics.emit(.Empty_Statement, common.collapse_span(tok.span), "empty statement")
		return nil, true

	case Punctuation.LDSquare:
		block := _block(ps)
		return block, block != nil

	case Keyword.Return:
		_advance(ps)
		value := _expr(ps)
		end_span := tok.span
		if value != nil {
			end_span = ast.span(value)
		}
		ret := new(ast.Return_Statement)
		ret^ = {
			span  = common.merge_spans(tok.span, end_span),
			value = value,
		}
		stmt = ret

	case Keyword.Yield:
		_advance(ps)
		value := _expr(ps)
		if value == nil {
			_error_here(ps, "expected an expression here")
			return nil, false
		}
		ret := new(ast.Fail_Statement)
		ret^ = {
			span  = common.merge_spans(tok.span, ast.span(value)),
			value = value,
		}
		stmt = ret

	case Keyword.Fail:
		_advance(ps)
		value := _expr(ps)
		end_span := tok.span
		if value != nil {
			end_span = ast.span(value)
		}
		ret := new(ast.Fail_Statement)
		ret^ = {
			span  = common.merge_spans(tok.span, end_span),
			value = value,
		}
		stmt = ret

	case Keyword.Continue:
		_advance(ps)
		stmt_span := tok.span
		label: Maybe(common.Name)
		if n, ok := _match_typed(ps, Identifier); ok {
			label = _name(n)
			stmt_span = common.merge_spans(tok.span, label.?.span)
		}

		cont := new(ast.Continue_Statement)
		cont^ = {
			span  = stmt_span,
			label = label,
		}
		stmt = cont

	case Keyword.Break:
		_advance(ps)
		stmt_span := tok.span
		label: Maybe(common.Name)
		if n, ok := _match_typed(ps, Identifier); ok {
			label = _name(n)
			stmt_span = common.merge_spans(tok.span, label.?.span)
		}

		brk := new(ast.Break_Statement)
		brk^ = {
			span  = stmt_span,
			label = label,
		}
		stmt = brk

	case Keyword.Let:
		stmt = _const_or_var(ps, ast.Local_Variable)
	case Keyword.Const:
		stmt = _const_or_var(ps, ast.Constant_Def)

	case Keyword.If:
		ifs := _if(ps)
		return ifs, ifs != nil

	case Keyword.Loop:
		loop := _loop(ps)
		return loop, loop != nil

	case:
		stmt = _simple_stmt(ps)
	}

	if stmt == nil {
		_error_here(ps, "expected a statement here")
		return nil, false
	}

	if _end_of_statement(ps) {
		return stmt, true
	}

	return nil, false
}

_simple_stmt :: proc(ps: ^Parser_State) -> ast.Statement {
	expr := _expr(ps)
	if expr == nil {
		return nil
	}

	lookahead, lookahead_ok := _peek(ps, 0, 2)
	if lookahead_ok {
		if op, op_ok := _binary_op(lookahead[0]);
		   op_ok && lookahead[1].what == Punctuation.Assign {
			ps.cur_token += 2
			rhs := _expr(ps)
			if rhs == nil {
				_error_here(ps, "expected an expression here")
				return nil
			}
			assignment := new(ast.Compound_Assign_Statement)
			assignment^ = {
				span = common.merge_spans(ast.span(expr), ast.span(rhs)),
				op   = op,
				dest = expr,
				expr = rhs,
			}
			return assignment
		}
	}

	if _just_match(ps, Punctuation.Assign) {
		rvalue := _expr(ps)
		if rvalue == nil {
			_error_here(ps, "expected an expression here")
			return nil
		}
		assignment := new(ast.Assign_Statement)
		assignment^ = {
			span = common.merge_spans(ast.span(expr), ast.span(rvalue)),
			dest = expr,
			expr = rvalue,
		}
		return assignment
	}

	expr_stmt := new(ast.Expr_Statement)
	expr_stmt^ = {
		span = ast.span(expr),
		expr = expr,
	}
	return expr_stmt
}

_if :: proc(ps: ^Parser_State) -> ^ast.If_Statement {
	if_tok, ok := _pop(ps)
	assert(ok && if_tok.what == Keyword.If)

	condition := _expr(ps)
	if condition == nil {
		_error_here(ps, "expected a condition expression here")
		return nil
	}

	body := _block(ps)
	if body == nil {
		return nil
	}

	alt: type_of(ast.If_Statement{}.alt)
	end_span := body.span

	if _just_match(ps, Keyword.Else) {
		if _would_match(ps, Keyword.If) {
			alt_if := _if(ps)
			end_span = alt_if.span
			alt = alt_if
		} else {
			alt_block := _block(ps)
			if alt_block == nil {
				return nil
			}
			end_span = alt_block.span
			alt = alt_block
		}
	}

	ifstmt := new(ast.If_Statement)
	ifstmt^ = {
		span      = common.merge_spans(if_tok.span, end_span),
		condition = condition,
		body      = body,
		alt       = alt,
	}

	return ifstmt
}


_loop :: proc(ps: ^Parser_State) -> ast.Statement {
	loop_tok, ok := _pop(ps)
	assert(ok && loop_tok.what == Keyword.Loop)

	label: Maybe(ast.Name)
	if m, ok := _match(ps, Punctuation.LSquare, M.Identifier, Punctuation.RSquare); ok {
		label = _name(m[1])
	}

	_each_loop :: proc(
		ps: ^Parser_State,
		loop_kw_span: common.Span,
		label: Maybe(ast.Name),
		index: Maybe(ast.Name),
		value: ast.Name,
	) -> ^ast.Each_Loop {
		first := _expr(ps)

		over: type_of(ast.Each_Loop{}.over)
		if range_tok, ok := _match_any(ps, Punctuation.RangeExcl, Punctuation.RangeIncl); ok {
			end := _expr(ps)
			by: ast.Expression
			if _just_match(ps, Keyword.By) {
				by = _expr(ps)
			}
			range := new(ast.Range_Expr)
			range^ = {
				span      = common.merge_spans(
					ast.span(first),
					ast.span(end) if by == nil else ast.span(by),
				),
				start     = first,
				end       = end,
				by        = by,
				inclusive = range_tok.what == Punctuation.RangeIncl,
			}
			over = range
		} else {
			over = first
		}

		body := _block(ps)
		if body == nil {
			return nil
		}

		loop := new(ast.Each_Loop)
		loop^ = {
			span  = common.merge_spans(loop_kw_span, body.span),
			label = label,
			index = index,
			value = value,
			over  = over,
			body  = body,
		}
		return loop
	}

	if m, ok := _match(ps, M.Identifier, Punctuation.Comma, M.Identifier, Keyword.In); ok {
		return _each_loop(ps, loop_tok.span, label, _name(m[0]), _name(m[2]))
	} else if m, ok := _match(ps, M.Identifier, Keyword.In); ok {
		return _each_loop(ps, loop_tok.span, label, nil, _name(m[0]))
	}

	inits := make([dynamic]^ast.Local_Variable)
	steps := make([dynamic]ast.Statement)
	condition: ast.Expression
	condition_position: common.Loop_Condition_Position

	more_ok := true

	for more_ok && _would_match(ps, Keyword.Let) {
		decl := _const_or_var(ps, ast.Local_Variable)
		if decl == nil {
			return nil
		}
		append(&inits, decl)
		if !_just_match(ps, Punctuation.Comma) {
			more_ok = false
		}
	}

	for more_ok && _just_match(ps, Keyword.Step) {
		stmt := _simple_stmt(ps)
		if stmt == nil {
			_error_here(ps, "expected a simple statement here")
			return nil
		}
		append(&steps, stmt)
		if !_just_match(ps, Punctuation.Comma) {
			more_ok = false
		}
	}

	pre_cond_at := len(steps)
	if more_ok && _just_match(ps, Keyword.While) {
		condition_position = .Before
		condition = _expr(ps)
		if condition == nil {
			return nil
		}
		if !_just_match(ps, Punctuation.Comma) {
			more_ok = false
		}
	}

	for more_ok && _just_match(ps, Keyword.Step) {
		stmt := _simple_stmt(ps)
		if stmt == nil {
			_error_here(ps, "expected a simple statement here")
			return nil
		}
		append(&steps, stmt)
		if !_just_match(ps, Punctuation.Comma) {
			more_ok = false
		}
	}

	body := _block(ps)
	if body == nil {
		return nil
	}

	if _just_match(ps, Keyword.While) {
		if condition_position == .Before {
			_error_here(ps, "loop condition can be before or after the body, not both")
		}
		condition_position = .After
		condition = _expr(ps)
		if condition == nil {
			return nil
		}
		if !_end_of_statement(ps) {
			return nil
		}
	}

	loop := new(ast.Step_Loop)
	loop^ = {
		span       = common.merge_spans(
			loop_tok.span,
			ast.span(condition) if condition_position == .After else body.span,
		),
		label      = label,
		init       = inits[:],
		pre_steps  = steps[:pre_cond_at],
		post_steps = steps[pre_cond_at:],
		condition  = condition,
		cond_pos   = condition_position,
		body       = body,
	}
	return loop
}
