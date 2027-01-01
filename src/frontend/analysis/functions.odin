package analysis

import "core:slice"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"


Func_Translation_Error :: enum {
	OK,
	Invalid_Types,
}

translate_function_signature :: proc(
	ts: ^Translation_State,
	symbol: ^$FN,
	scope: resolver.Scope,
	ignore_shadowing := false,
) -> (
	err: Func_Translation_Error,
) where FN == resolver.Function ||
	FN == resolver.Foreign_Function {
	err = .Invalid_Types
	func := symbol.ast

	flags, annotations := _process_func_annotations(ts, symbol, scope)

	params := make(
		[dynamic]^resolver.Formal_Parameter,
		0,
		len(symbol.ast.params),
		context.temp_allocator,
	)
	params_scope := resolver.new_scope(symbol.defined_in, ts.allocator)

	process_params: for ast_param in func.params {
		for prev_param in params {
			if ast_param.name.id == prev_param.name {
				diagnostics.emit(
					.Duplicate_Local,
					ast_param.name.span,
					"duplicate parameter name '%s'",
					ast_param.name.id,
				)
				continue process_params
			}
		}

		ptype, pt_ok := build_type(ts, ast_param.type, scope)
		if ptype == nil {
			continue
		}

		punit: hir.Realized_Unit
		if ast_param.unit != nil {
			pu_ok: bool
			punit, pu_ok = build_unit(ts, ast_param.unit, scope)
			if !pu_ok {
				continue
			}
		} else {
			continue
		}

		pdefault: ^hir.Const_Expr
		if ast_param.default != nil {
			built_default, def_ok := build_expr(ts, ast_param.default, scope, ptype)
			if const_default, ok := built_default.(^hir.Const_Expr); ok {
				pdefault = const_default
			} else {
				diagnostics.emit(
					.Not_Compile_Time_Known,
					resolver.expression_span(ast_param.default),
					"default value for '%s' is not known at compile-time",
					ast_param.name.id,
				)
				continue
			}
		} else {
			pdefault = nil
		}

		param := resolver.new_symbol(
			ts.symbol_resolver,
			resolver.Formal_Parameter,
			ast_param.name.id,
		)
		param.ast = ast_param
		param.state = .Done
		param.hir = new(hir.Formal_Parameter, ts.output.allocator)
		param.hir^ = {
			span    = ast_param.span,
			id      = param.id,
			name    = ast_param.name,
			type    = ptype,
			unit    = punit,
			default = pdefault,
		}

		append(&params, param)
		resolver.define_local(
			params_scope,
			ast_param.name,
			param,
			warn_shadowing = {} if ignore_shadowing else {.Builtins},
		)
	}

	return_value: ^hir.Func_Return
	if ret := func.returns; ret != nil {
		rtype, rt_ok := build_type(ts, ret.type, scope)
		runit, ru_ok := build_unit(ts, ret.unit, scope)

		if !rt_ok || !ru_ok {
			return .Invalid_Types
		}

		return_value = new(hir.Func_Return, ts.output.allocator)
		return_value^ = {
			span = ret.span,
			type = rtype,
			unit = runit,
		}
	}

	err_type: hir.Type
	if func.error_type != nil {
		err_type = build_type(ts, func.error_type, scope) or_else nil
	} else {
		err_type = nil
	}
	if func.fallible {
		flags |= {.Fallible}
	}

	requires: hir.Capability_Expression = nil
	if func.requires != nil {
	}

	when FN == resolver.Function {
		symbol.hir = new(hir.Func_Definition, ts.output.allocator)
		symbol.hir^ = {
			span        = func.span,
			id          = symbol.id,
			name        = func.name,
			params      = slice.mapper(
				params[:],
				proc(p: ^resolver.Formal_Parameter) -> ^hir.Formal_Parameter {
					return p.hir
				},
				ts.output.allocator,
			),
			ret         = return_value,
			err         = err_type,
			flags       = flags,
			requires    = requires,
			annotations = annotations[:],
		}
		append(&ts.pending_bodies, Pending_Function_Body{func = symbol, root_scope = params_scope})
		append(&ts.hir_items.funcs, symbol.hir)
	} else {
		fn_name, has_name := func.name.?
		if !has_name {
			diagnostics.emit(
				.Unnamed_Foreign_Function,
				func.span,
				"foreign functions cannot be anonymous",
			)
		}
		symbol.hir = new(hir.Foreign_Function, ts.output.allocator)
		symbol.hir^ = {
			span        = func.span,
			id          = symbol.id,
			name        = fn_name,
			params      = slice.mapper(
				params[:],
				proc(p: ^resolver.Formal_Parameter) -> ^hir.Formal_Parameter {
					return p.hir
				},
				ts.output.allocator,
			),
			ret         = return_value,
			err         = err_type,
			flags       = flags,
			requires    = requires,
			annotations = annotations[:],
			link_name   = fn_name.id, // TODO: thread this from annotations
		}
	}

	hir.func_derive_type(symbol.hir, ts.output.allocator)
	return .OK
}

build_function_body :: proc(
	ts: ^Translation_State,
	symbol: ^resolver.Function,
	scope: resolver.Scope,
) -> Func_Translation_Error {
	assert(symbol != nil)
	assert(symbol.ast != nil)
	assert(symbol.hir != nil)
	body := build_block(ts, symbol.ast.body, symbol, scope)
	assert(body != nil)
	symbol.hir.body = body
	return .OK
}

_process_func_annotations :: proc(
	ts: ^Translation_State,
	symbol: ^$FN,
	scope: resolver.Scope,
) -> (
	hir.Func_Flags,
	[]^hir.Annotation,
) where FN == resolver.Function ||
	FN == resolver.Foreign_Function {
	D :: struct {
		symbol: ^FN,
		flags:  hir.Func_Flags,
	}
	d := D {
		symbol = symbol,
	}

	_handle_func_annotation :: proc(
		ts: ^Translation_State,
		annotation: ^ast.Annotation,
		scope: resolver.Scope,
		name: common.Identifier,
		data: rawptr,
	) -> bool {
		d := cast(^D)data
		switch name {
		case "pure":
			when FN == resolver.Function {
				if len(annotation.args) > 0 {
					diagnostics.emit(
						.Annotation_Arity_Mismatch,
						annotation.base.span,
						"builtin annotation @pure does not take arguments",
					)
					return false
				}
				d.flags |= {.Pure}
				diagnostics.emit(
					.Not_Implemented,
					diagnostics.Level.Notice,
					annotation.span,
					"pure function verification is not yet implemented",
				)
				return true
			}
		case "deprecated":
			when FN == resolver.Function {
				switch len(annotation.args) {
				case 0:
					d.symbol.deprecated_msg = ""
				case 1:
					if msg, ok := eval_const_str(ts, annotation.args[0].expr, scope); ok {
						d.symbol.deprecated_msg = msg
					}
					return true
				case 2:
					diagnostics.emit(
						.Annotation_Arity_Mismatch,
						annotation.base.span,
						"builtin annotation @deprecated does takes 0 or 1 arguments",
					)
				}
			}
		case "calling_convention":
			panic("TODO: @calling_convention")
		case "doc":
			panic("TODO: @doc")
		case "linkage":
			panic("TODO: @linkage")
		case:
			diagnostics.emit(
				.Invalid_Annotation_Target,
				annotation.base.span,
				"builtin annotation '%s' cannot be applied to " +
				("foreign functions" when FN == resolver.Foreign_Function else "functions"),
				name,
			)
		}
		return false
	}

	annotations, _ := process_annotations(
		ts,
		symbol.ast.annotations,
		scope,
		_handle_func_annotation,
		&d,
	)
	return d.flags, annotations
}

_Argument :: struct {
	span:  common.Span,
	value: Eval_Result,
	name:  Maybe(common.Name),
}

_arg_list :: proc(
	ts: ^Translation_State,
	in_args: []ast.Argument,
	scope: resolver.Scope,
) -> (
	[]_Argument,
	bool,
) {
	args := make([dynamic]_Argument, 0, len(in_args), context.temp_allocator)

	ok := true
	passing_names := false
	for arg, i in in_args {
		value := evaluate(ts, arg.expr, scope)
		if _, is_poison := util.chain_extract(value, hir.Expression, ^hir.Poison);
		   is_poison || value == nil {
			ok = false
			continue
		}

		has_value := false
		switch value in value {
		case hir.Expression:
			has_value = hir.has_value(value)
		case Comptime_Value:
			has_value = true
		case Placeholder:
			diagnostics.emit(.Symbol_Not_Argument, arg.span, "_ is not valid as an argument")
			ok = false
			continue
		case ^resolver.Import:
			diagnostics.emit(.Symbol_Not_Argument, arg.span, "imports are not valid as arguments")
			ok = false
			continue
		case ^resolver.Builtin:
			diagnostics.emit(.Symbol_Not_Argument, arg.span, "builtins are not valid as arguments")
			ok = false
			continue
		}

		if passing_names && arg.name == nil {
			diagnostics.emit(
				.Unnamed_Arg_After_Named_Arg,
				arg.span,
				"cannot pass an unnamed argument after a named argument",
			)
			ok = false
		}
		if arg.name != nil {
			passing_names = true
		}

		if !has_value {
			diagnostics.emit(
				.Invalid_Nullary_Expression,
				ast.span(arg.expr),
				"this expression returns no values",
			)
			ok = false
			continue
		}

		append(&args, _Argument{span = arg.span, name = arg.name, value = value})
	}

	if !ok {
		return nil, false
	}

	shrink(&args)
	return args[:], true
}

_build_func_call :: proc(
	ts: ^Translation_State,
	span: common.Span,
	callee: hir.Expression,
	signature: ^hir.Func_Type,
	arg_exprs: []_Argument,
) -> hir.Expression {
	param_arg_idxs := make([]int, len(signature.params), context.temp_allocator)
	for &idx in param_arg_idxs {
		idx = -1
	}

	static_func, is_static := callee.(^hir.Static_Func_Expr)
	sf_params := hir.params(static_func.func)
	next_param := 0
	for arg, arg_idx in arg_exprs {
		param_idx := next_param
		if arg.name != nil {
			if !is_static {
				diagnostics.emit(
					.Named_Argument_Requires_Static_Callee,
					arg.span,
					"named arguments require a statically known function",
				)
				return poison(ts, span)
			}
			param_idx = -1
			for param, i in sf_params {
				if arg_name, has_name := arg.name.?; has_name && param.name.id == arg_name.id {
					param_idx = i
					break
				}
			}
			if param_idx < 0 {
				diagnostics.emit(
					.Unknown_Named_Argument,
					arg.span,
					"function has no parameter named '%s'",
					arg.name.?,
				)
				return poison(ts, span)
			}
		} else {
			next_param += 1
		}

		if param_idx >= len(signature.params) {
			diagnostics.emit(
				.Call_Arity_Mismatch,
				span,
				"function expects %d values, but the call passes %d",
				len(signature.params),
				len(arg_exprs),
			)
			return poison(ts, span)
		}
		if param_arg_idxs[param_idx] >= 0 {
			diagnostics.emit(
				.Duplicate_Argument,
				arg.span,
				"parameter '%s' is passed more than once",
				sf_params[param_idx].name.id,
			)
			return poison(ts, span)
		}
		param_arg_idxs[param_idx] = arg_idx
	}

	for arg_idx, param_idx in param_arg_idxs {
		if arg_idx < 0 && (!is_static || sf_params[param_idx].default == nil) {
			diagnostics.emit(
				.Call_Arity_Mismatch,
				span,
				"function expects %d values, but the call passes %d",
				len(signature.params),
				len(arg_exprs),
			)
			return poison(ts, span)
		}
	}

	converted := make([]hir.Expression, len(arg_exprs), context.temp_allocator)
	for arg, i in arg_exprs {
		if value, ok := arg.value.(hir.Expression); ok {
			converted[i] = value
		}
	}
	for arg_idx, param_idx in param_arg_idxs {
		if arg_idx < 0 {
			continue
		}
		expected := signature.params[param_idx]
		arg := arg_exprs[arg_idx]
		actual_type: Comptime_Type
		actual_unit: hir.Realized_Unit
		switch value in arg.value {
		case Comptime_Value:
			actual_type = value.type
			actual_unit = value.unit
		case hir.Expression:
			value_ok: bool
			actual_type, actual_unit, value_ok = hir.type_and_unit(value)
			assert(value_ok)
		case ^resolver.Import, ^resolver.Builtin, Placeholder:
			unreachable()
		}
		if !_type_implicitly_converts(expected.type, actual_type) {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg.span,
				"parameter requires a %s, but the argument is a %s",
				expected.type,
				actual_type,
			)
			return poison(ts, span)
		}

		_, factor, unit_ok := _coerce_units(expected.unit, actual_unit)
		if !unit_ok {
			diagnostics.emit(
				.Argument_Unit_Mismatch,
				arg.span,
				"parameter unit (%v) does not match argument unit (%v)",
				expected.unit,
				actual_unit,
			)
			return poison(ts, span)
		}

		if value, comptime := arg.value.(Comptime_Value); comptime {
			ok: bool
			converted[arg_idx], ok = materialize_value(ts, value, arg.span, expected.type)
			if !ok {
				return poison(ts, span)
			}
		} else if !types_equal(expected.type, actual_type) {
			cast_expr := new(hir.Cast_Expr, ts.output.allocator)
			cast_expr^ = {
				span = arg.span,
				expr = converted[arg_idx],
				to   = expected.type,
				type = expected.type,
				unit = actual_unit,
			}
			converted[arg_idx] = cast_expr
		}

		if _unit_is_flexible(actual_unit) {
			hir.set_unit(&converted[arg_idx], expected.unit)
		} else if !_units_equal(expected.unit, actual_unit) {
			conversion := new(hir.Unit_Conversion_Expr, ts.output.allocator)
			conversion^ = {
				span   = arg.span,
				expr   = converted[arg_idx],
				type   = expected.type,
				unit   = expected.unit,
				factor = exact.clone(factor, ts.output.allocator),
			}
			converted[arg_idx] = conversion
		}
	}

	args := make([dynamic]hir.Expression, 0, len(signature.params), ts.output.allocator)
	appended := make([]bool, len(arg_exprs), context.temp_allocator)
	for arg_idx, param_idx in param_arg_idxs {
		if arg_idx < 0 {
			append(&args, sf_params[param_idx].default)
			continue
		}
		if !appended[arg_idx] {
			append(&args, converted[arg_idx])
			appended[arg_idx] = true
		}
	}
	shrink(&args)

	if is_static {
		call := new(hir.Static_Call_Expr, ts.output.allocator)
		return_type: hir.Type
		return_unit: hir.Realized_Unit
		if signature.ret != nil {
			return_type = signature.ret.type
			return_unit = signature.ret.unit
		}
		call^ = {
			span = span,
			type = return_type,
			unit = return_unit,
			func = static_func.func,
			args = args[:],
		}
		return call
	} else {
		call := new(hir.Dynamic_Call_Expr, ts.output.allocator)
		return_type: hir.Type
		return_unit: hir.Realized_Unit
		if signature.ret != nil {
			return_type = signature.ret.type
			return_unit = signature.ret.unit
		}
		call^ = {
			span   = span,
			type   = return_type,
			unit   = return_unit,
			callee = callee,
			args   = args[:],
		}
		return call
	}
}
