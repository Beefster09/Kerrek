package parser

import "../../common"
import "../ast"
import "../diagnostics"
import "core:strings"


_func_def :: proc(ps: ^Parser_State) -> ^ast.Func_Definition {
	return #force_inline _func_def_or_sig(ps, ast.Func_Definition)
}

_func_signature :: proc(ps: ^Parser_State) -> ^ast.Func_Signature {
	return #force_inline _func_def_or_sig(ps, ast.Func_Signature)
}

_func_def_or_sig :: proc(
	ps: ^Parser_State,
	$T: typeid,
) -> ^T where T == ast.Func_Definition ||
	T == ast.Func_Signature {
	func_keyword, has_keyword := _match(ps, Keyword.Func)
	assert(has_keyword)

	func_name, has_name := _match1(ps, Identifier)
	when T == ast.Func_Definition {
		if !has_name {
			_error_here(ps, "expected function name")
			return nil
		}
	}

	params, has_param_list := _param_list(ps)
	if !has_param_list {
		_error_here(ps, "expected a parameter list")
		return nil
	}

	return_value: ^ast.Func_Return
	error_type: ast.Type_Expression
	fallible := false
	if _just_match(ps, Punctuation.Arrow) {
		start_span: ast.Span
		if next, ok := _peek(ps); ok {
			start_span = common.collapse_span(next.span)
		} else {
			_error_here(ps, "expected a return type here")
			return nil
		}

		return_type := _type_expr(ps)
		if return_type == nil {
			_error_here(ps, "expected a return type here")
			return nil
		}

		unit: ast.Declared_Unit
		end_span := _type_span(return_type)
		if _just_match(ps, Punctuation.Bar) {
			parsed_unit := _compound_unit(ps)
			if parsed_unit == nil {
				_error_here(ps, "expected a unit here")
				return nil
			}
			unit = parsed_unit
			end_span = parsed_unit.span
		} else {
			no_unit := new(ast.No_Unit)
			no_unit.span = _span_between(ps)
			unit = no_unit
		}
		assert(unit != nil)

		return_value = new(ast.Func_Return)
		return_value^ = {
			span = common.merge_spans(start_span, end_span),
			type = return_type,
			unit = unit,
		}

		if _just_match(ps, Punctuation.Bang) {
			error_type = _type_expr(ps)
			fallible = true
		}
	}

	// TODO: capabilities, defer with, etc...

	when T == ast.Func_Definition {
		body := _block(ps)
		_end_of_statement(ps, required = false)
		if body == nil {
			_error_here(ps, "function body required")
			return nil
		}

		function := new(ast.Func_Definition)
		function^ = {
			span       = common.merge_spans(func_keyword[0].span, body.span),
			name       = _name(func_name),
			params     = params,
			returns    = return_value,
			error_type = error_type,
			fallible   = fallible,
			body       = body,
		}
		return function

	} else {
		function := new(ast.Func_Signature)
		function^ = {
			span       = common.merge_spans(
				func_keyword[0].span,
				ps.tokens[ps.cur_token - 1].span,
			),
			name       = _name(func_name) if has_name else nil,
			params     = params,
			returns    = return_value,
			error_type = error_type,
			fallible   = fallible,
		}
		return function
	}
}


_param_list :: proc(ps: ^Parser_State) -> ([]^ast.Formal_Parameter, bool) {
	if !_just_match(ps, Punctuation.LParen) {
		return nil, false
	}

	params := make([dynamic]^ast.Formal_Parameter)
	for {
		match, ok := _match(ps, M.Identifier, Punctuation.Colon)
		if !ok {
			break
		}

		param_type := _type_expr(ps, allow_generics = true)
		if param_type == nil {
			return nil, false
		}

		unit: ast.Declared_Unit
		if _just_match(ps, Punctuation.Bar) {
			parsed_unit := _compound_unit(ps)
			if parsed_unit == nil {
				_error_here(ps, "expected a unit here")
				return nil, false
			}
			unit = parsed_unit
		} else {
			inferred_unit := new(ast.Inferred_Unit)
			inferred_unit.span = _span_between(ps)
			unit = inferred_unit
		}
		assert(unit != nil)

		default: ast.Expression
		if _just_match(ps, Punctuation.Assign) {
			default = _expr(ps)
		}

		param := new(ast.Formal_Parameter)
		param^ = {
			span    = common.merge_spans(match[0].span, _type_span(param_type)),
			name    = _name(match[0]),
			type    = param_type,
			unit    = unit,
			default = default,
		}
		append(&params, param)

		if !_just_match(ps, Punctuation.Comma) {
			break
		}
	}

	if !_just_match(ps, Punctuation.RParen) {
		_error_here(ps, "expected end of parameter list")
		return nil, false
	}
	return params[:], true
}

_foreign_block :: proc(ps: ^Parser_State) -> ^ast.Foreign_Block {
	start, ok := _match(ps, Keyword.Foreign, M.String)
	if !ok {
		return nil
	}

	abi_str := start[1].what.(String)

	_just_match(ps, Punctuation.LCurly)

	funcs := make([dynamic]^ast.Func_Signature)

	for !_would_match(ps, Punctuation.RCurly) {
		fs := _func_signature(ps)
		if fs != nil && _end_of_statement(ps) {
			append(&funcs, fs)
		} else {
			_attempt_recovery(ps)
		}
	}

	rb, ended := _match(ps, Punctuation.RCurly)
	if !ended {
		return nil
	}

	abi_id, intern_err := strings.intern_get(&common.ident_intern, abi_str.value)
	assert(intern_err == nil, "unable to intern foreign ABI id")

	foreign_block := new(ast.Foreign_Block)
	foreign_block^ = {
		span      = common.merge_spans(start[0].span, rb[0].span),
		abi_id    = common.Identifier(abi_id),
		functions = funcs[:],
	}
	return foreign_block
}
