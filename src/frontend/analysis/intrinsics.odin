package analysis

import "base:runtime"
import "core:fmt"
import "core:reflect"
import "core:slice"
import "core:strings"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"
import "../units"

Intrinsic_Signature :: struct {
	builtin_id:   resolver.Builtin_ID,
	intrinsic_id: common.Identifier,
	arguments:    []Intrinsic_Parameter,
}
Intrinsic_Parameter :: struct {
	name: Maybe(common.Identifier),
	type: union {
		hir.Type,
		_Is_Type_Func,
		_Type_Same_As,
	},
}
_Is_Type_Func :: #type proc(type: Comptime_Type) -> bool
_Type_Same_As :: struct {
	arg_index: int,
}

INTRINSIC_SIGNATURES := []Intrinsic_Signature {
	{.Bit_Count_Ones, "popcnt", {{type = _is_sized_unsigned_int}}},
}

_eval_intrinsic_call :: proc(
	ts: ^Translation_State,
	callish: ^ast.Callish_Expr,
	callee: ^resolver.Builtin,
	scope: resolver.Scope,
) -> Eval_Result {
	arg_exprs, args_ok := _arg_list(ts, callish.args, scope)
	if !args_ok {
		return hir.Expression(poison(ts, callish.span))
	}

	_check_arity :: proc(
		fn_name: string,
		span: common.Span,
		args: []_Argument,
		expected: int,
	) -> bool {
		if len(args) != expected {
			diagnostics.emit(
				.Call_Arity_Mismatch,
				span,
				"%s() takes %d argument%s, got %d",
				fn_name,
				expected,
				"s" if expected != 1 else "",
				len(args),
			)
			return false
		}

		for arg in args {
			if arg.name != nil {
				diagnostics.emit(
					.Invalid_Named_Argument,
					span,
					"%s() does not take named arguments",
					fn_name,
				)
				return false
			}
		}

		return true
	}

	#partial switch callee.id {
	case .Type_Size:
		if !_check_arity("sizeof", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

		arg, arg_is_expr := arg_exprs[0].value.(hir.Expression)

		if arg_is_expr {
			if type, is_type := arg.(hir.Type); is_type {
				return Comptime_Value {
					value = exact.Rat{i128(size_of_type(type)), i128(1)},
					type = Flexible_Type{affinity = .Integer},
					unit = hir.Indeterminate_Unit.Flexible,
				}
			}

			if type, _, has_type := hir.type_and_unit(arg); has_type {
				return Comptime_Value {
					value = exact.Rat{i128(size_of_type(type)), i128(1)},
					type = Flexible_Type{affinity = .Integer},
					unit = hir.Indeterminate_Unit.Flexible,
				}
			}
		}

		diagnostics.emit(
			.Argument_Type_Mismatch,
			arg_exprs[0].span,
			"sizeof can only be called on a type or an expression with a concrete type",
		)
		return hir.Expression(poison(ts, callish.span))

	case .Abs:
		if !_check_arity("abs", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

		if const_arg, is_comptime := arg_exprs[0].value.(Comptime_Value); is_comptime {
			panic("TODO: const eval of abs(...)")
		}

		arg, arg_is_expr := arg_exprs[0].value.(hir.Expression)
		arg_type, arg_unit, arg_has_type := hir.type_and_unit(arg)
		if !arg_is_expr || !arg_has_type || !is_signed(arg_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"abs() can only be called on signed numeric values",
			)
			if arg_has_type {
				diagnostics.note(diag, "this value is a %s", arg_type)
			}
			return hir.Expression(poison(ts, callish.span))
		}

		once := ensure_once(ts, arg)

		ternary := new(hir.Condition_Expr, ts.output.allocator)
		cond := new(hir.Binop_Expr, ts.output.allocator)
		zero := new(hir.Const_Expr, ts.output.allocator)
		negative := new(hir.Unary_Expr, ts.output.allocator)
		ternary^ = {
			span      = callish.span,
			condition = cond,
			if_true   = negative,
			if_false  = once,
			type      = arg_type,
			unit      = arg_unit,
		}
		cond^ = {
			span = callish.span,
			op   = .Less,
			lhs  = once,
			rhs  = zero,
			type = hir.Primitive_Type.Boolean,
		}
		zero^ = {
			span  = common.collapse_span_to_end(callish.span),
			value = hir.Zero_Of{arg_type},
			type  = arg_type,
			unit  = arg_unit,
		}
		negative^ = {
			span = callish.span,
			op   = .Negate,
			expr = once,
			type = arg_type,
			unit = arg_unit,
		}
		return hir.Expression(ternary)

	case .Min:
		return _eval_minmax(ts, "min", .Less, arg_exprs, callish.span)
	case .Max:
		return _eval_minmax(ts, "max", .Greater, arg_exprs, callish.span)

	case .Len:
		if !_check_arity("len", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

		return _eval_len(ts, arg_exprs[0].value, arg_exprs[0].span, callish.span)

	case .Cap:
		if !_check_arity("cap", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

		return _eval_cap(ts, arg_exprs[0].value, arg_exprs[0].span, callish.span)

	case .Shape:
		if !_check_arity("shape", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

	case .Count:
		if !_check_arity("count", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

	case .DataPtr:
		if !_check_arity("data_ptr", callish.span, arg_exprs, 1) {
			return hir.Expression(poison(ts, callish.span))
		}

		return _eval_data_ptr(ts, arg_exprs[0].value, arg_exprs[0].span, callish.span)

	case .PtrAdd:
		if !_check_arity("ptr_add", callish.span, arg_exprs, 2) {
			return hir.Expression(poison(ts, callish.span))
		}

		ptr, ptr_is_expr := arg_exprs[0].value.(hir.Expression)
		ptr_type, ptr_unit, ptr_ok := hir.type_and_unit(ptr)

		if !ptr_is_expr || !ptr_ok || !is_pointer(ptr_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of ptr_add must be a pointer",
			)
			if ptr_ok {
				diagnostics.note(diag, "the type of this expression is %s", ptr_type)
			}
			return hir.Expression(poison(ts, callish.span))
		}

		offset, offset_mat_ok := materialize_expression(ts, arg_exprs[1].value, arg_exprs[1].span)
		offset_type, _, offset_ok := hir.type_and_unit(offset)

		if !offset_mat_ok || !offset_ok || !is_integer(offset_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[1].span,
				"second argument of ptr_add must be an integer",
			)
			if offset_ok {
				diagnostics.note(diag, "the type of this expression is %s", offset_type)
			}
			return hir.Expression(poison(ts, callish.span))
		}

		ptr_add := new(hir.Ptr_Add_Expr, ts.output.allocator)
		ptr_add^ = {
			span   = callish.span,
			ptr    = ptr,
			offset = offset,
			type   = ptr_type,
			unit   = ptr_unit,
		}
		return hir.Expression(ptr_add)

	case .PtrCast:
		if !_check_arity("ptr_cast", callish.span, arg_exprs, 2) {
			return hir.Expression(poison(ts, callish.span))
		}

		new_type, type_ok := util.chain_extract(arg_exprs[0].value, hir.Expression, hir.Type)
		if !type_ok || !is_pointer(new_type) {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of ptr_cast must be a pointer type",
			)
			return hir.Expression(poison(ts, callish.span))
		}

		ptr, ptr_is_expr := arg_exprs[1].value.(hir.Expression)
		ptr_type, ptr_unit, ptr_ok := hir.type_and_unit(ptr)

		if !ptr_is_expr || !ptr_ok || !is_pointer(ptr_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[1].span,
				"second argument of ptr_cast must be a pointer",
			)
			if ptr_ok {
				diagnostics.note(diag, "the type of this expression is %s", ptr_type)
			}
			return hir.Expression(poison(ts, callish.span))
		}

		return _eval_cast(ts, new_type, ptr, callish.span, hir.span(ptr), .Pointer)

	case .Transmute:
		if !_check_arity("transmute", callish.span, arg_exprs, 2) {
			return hir.Expression(poison(ts, callish.span))
		}

		new_type, type_ok := util.chain_extract(arg_exprs[0].value, hir.Expression, hir.Type)
		if !type_ok {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of transmute must be a type",
			)
			return hir.Expression(poison(ts, callish.span))
		}

		value, value_is_expr := arg_exprs[1].value.(hir.Expression)
		value_type, value_unit, value_ok := hir.type_and_unit(value)
		if !value_is_expr || !value_ok {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"second argument of transmute must be a value",
			)
			return hir.Expression(poison(ts, callish.span))
		}

		// TODO: check that the new type is the same size as the value's type

		if is_pointer(new_type) && is_pointer(value_type) {
			diagnostics.emit(
				.Dubious_Cast,
				callish.span,
				"transmute should not be used to cast pointers. Use ptr_cast instead.",
			)
		}

		return _eval_cast(ts, new_type, value, callish.span, arg_exprs[1].span, .Transmute)

	case .Bit_Cast:
		if !_check_arity("bits.cast", callish.span, arg_exprs, 2) {
			return hir.Expression(poison(ts, callish.span))
		}

		new_type, type_ok := util.chain_extract(arg_exprs[0].value, hir.Expression, hir.Type)
		if !type_ok {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of bits.cast must be a type",
			)
			return hir.Expression(poison(ts, callish.span))
		}

		value, value_is_expr := arg_exprs[1].value.(hir.Expression)
		value_type, value_unit, value_ok := hir.type_and_unit(value)
		if !value_is_expr || !value_ok {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"second argument of bits.cast must be a value",
			)
			return hir.Expression(poison(ts, callish.span))
		}

		// TODO: check the following properties:
		// - both types are the same size
		// - neither type contains pointers, recursively
		// - all possible bit patterns of both types are valid, thus:
		//   - no padding
		//   - no enums (even simple enums)
		//   - no strings

		if is_pointer(new_type) || is_pointer(value_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				callish.span,
				"bit casting cannot be used on pointers",
			)
			diagnostics.note(
				diag,
				"casting pointers is unsafe. Use unsafe.ptr_cast or unsafe.transmute instead",
				disposition = .Negative,
			)
		}

		return _eval_cast(ts, new_type, value, callish.span, arg_exprs[1].span, .Transmute)

	case .Bit_And:
		return _eval_bitwise_binop(ts, .Bitwise_And, arg_exprs, callish.span)

	case .Bit_Or:
		return _eval_bitwise_binop(ts, .Bitwise_Or, arg_exprs, callish.span)

	case .Bit_Xor:
		return _eval_bitwise_binop(ts, .Bitwise_Xor, arg_exprs, callish.span)

	case .Bit_Shift_Left:
		return _eval_bitwise_binop(ts, .Bitwise_Shift_Left, arg_exprs, callish.span)

	case .Bit_Rotate_Left:
		return _eval_bitwise_binop(ts, .Bitwise_Rotate_Left, arg_exprs, callish.span)

	case .Bit_Shift_Right:
		return _eval_bitwise_binop(ts, .Bitwise_Shift_Right, arg_exprs, callish.span)

	case .Bit_Rotate_Right:
		return _eval_bitwise_binop(ts, .Bitwise_Rotate_Right, arg_exprs, callish.span)

	case .Bit_Mask:
		if !_check_arity("bits.mask", callish.span, arg_exprs, 2) {
			return hir.Expression(poison(ts, callish.span))
		}

		start, start_ok := extract_const_int(arg_exprs[0].value, arg_exprs[0].span)
		end, end_ok := extract_const_int(arg_exprs[1].value, arg_exprs[1].span)

		if !start_ok || !end_ok {
			return hir.Expression(poison(ts, callish.span))
		}

		if start > end {
			diagnostics.emit(.TBD, callish.span, "invalid bit mask")
			return hir.Expression(poison(ts, callish.span))
		}

		top := exact.int_shl(i128(1), uint(end), context.temp_allocator)
		top = exact.sub(top, i128(1), context.temp_allocator)
		bottom := exact.int_shl(i128(1), uint(start), context.temp_allocator)
		bottom = exact.sub(bottom, i128(1), context.temp_allocator)
		return Comptime_Value {
			value = exact.Rat{exact.sub(top, bottom, ts.output.allocator), i128(1)},
			type = Flexible_Type{affinity = .Unsigned_Integer},
			unit = hir.Indeterminate_Unit.Flexible,
		}
	}

	diagnostics.emit(
		.Not_Implemented,
		callish.span,
		"intrinsic callable core::%s.%s (#%d: .%s)",
		resolver.BUILTIN_NAMESPACE_PACKAGES[callee.namespace].path,
		callee.name,
		callee.id,
		callee.id,
	)
	return hir.Expression(poison(ts, callish.span))
}

_eval_minmax :: proc(
	ts: ^Translation_State,
	fn_name: common.Identifier,
	op: common.Binary_Op,
	args: []_Argument,
	full_span: common.Span,
) -> Eval_Result {
	if len(args) < 2 {
		diagnostics.emit(
			.Call_Arity_Mismatch,
			full_span,
			"%s(...) requires at least 2 arguments",
			fn_name,
		)
		return hir.Expression(poison(ts, full_span))
	}

	accumulator: Eval_Result
	all_ok := true
	for arg, i in args {
		if arg.name != nil {
			diagnostics.emit(
				.Invalid_Named_Argument,
				arg.name.?.span,
				"%s(...) does not take named arguments",
				fn_name,
			)
			all_ok = false
		}

		arg_type, arg_unit, arg_ok := _type_and_unit(arg.value)
		if !arg_ok {
			all_ok = false
			continue
		}

		if accumulator == nil {
			accumulator = ensure_once(ts, arg.value)
			continue
		}

		acc_type, acc_unit, has_type := _type_and_unit(accumulator)
		prev_args_span := common.merge_spans(args[0].span, args[i - 1].span)
		span_so_far := common.merge_spans(args[0].span, arg.span)

		if result_type, coerce_ok := coerce(acc_type, arg_type); coerce_ok {
			arg_value := ensure_once(ts, arg.value)
			res_unit, lhs, rhs, unit_ok := _eval_binop_unit(
				ts,
				op,
				{prev_args_span, accumulator, acc_type, acc_unit},
				{arg.span, arg_value, arg_type, arg_unit},
				full_span,
			)
			if !unit_ok {
				return hir.Expression(poison(ts, full_span))
			}

			if l, r, ok := util.extract_pair(lhs, rhs, Comptime_Value); ok {
				if !_comptime_binop(op, l.value, r.value, ts.output.allocator).(bool) {
					accumulator = arg.value
				}
				continue
			}

			real_lhs, l_ok := materialize_expression(ts, lhs, prev_args_span, result_type)
			real_rhs, r_ok := materialize_expression(ts, rhs, arg.span, result_type)

			assert(l_ok && r_ok)

			real_lhs_type, real_lhs_unit, l_ok2 := hir.type_and_unit(real_lhs)
			real_rhs_type, real_rhs_unit, r_ok2 := hir.type_and_unit(real_rhs)
			assert(l_ok2 && r_ok2)

			inferred_type, inferred := infer_type(result_type, span_so_far)
			if !inferred {
				return hir.Expression(poison(ts, full_span))
			}

			if !types_equal(real_lhs_type, inferred_type) {
				cast_expr := new(hir.Cast_Expr, ts.output.allocator)
				cast_expr^ = {
					span = span_so_far,
					type = inferred_type,
					to   = inferred_type,
					unit = real_lhs_unit,
					expr = real_lhs,
				}
				real_lhs = ensure_once(ts, cast_expr)
			}

			if !types_equal(real_rhs_type, inferred_type) {
				cast_expr := new(hir.Cast_Expr, ts.output.allocator)
				cast_expr^ = {
					span = arg.span,
					type = inferred_type,
					to   = inferred_type,
					unit = real_rhs_unit,
					expr = real_rhs,
				}
				real_rhs = ensure_once(ts, cast_expr)
			}

			cmp := new(hir.Binop_Expr, ts.output.allocator)
			cmp^ = {
				span = span_so_far,
				op   = op,
				lhs  = real_lhs,
				rhs  = real_rhs,
				type = .Boolean,
				unit = res_unit,
			}
			cond := new(hir.Condition_Expr, ts.output.allocator)
			cond^ = {
				condition = cmp,
				if_true   = real_lhs,
				if_false  = real_rhs,
				span      = span_so_far,
				type      = inferred_type,
				unit      = res_unit,
			}
		} else {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg.span,
				"every argument of %s(...) must have compatible types",
				fn_name,
			)
			diagnostics.note(diag, "the type of this expression is %s", arg_type)
			diagnostics.reference(
				diag,
				prev_args_span,
				"the type determined so far is %s",
				acc_type,
			)
			return hir.Expression(poison(ts, full_span))
		}
	}

	if !all_ok {
		return hir.Expression(poison(ts, full_span))
	}

	return accumulator
}


_eval_len :: proc(
	ts: ^Translation_State,
	raw_arg: Eval_Result,
	arg_span, full_span: common.Span,
) -> Eval_Result {
	if const_arg, ok := raw_arg.(Comptime_Value); ok {
		if str_arg, ok := const_arg.value.(string); ok {
			return Comptime_Value {
				value = exact.Rat{i128(len(str_arg)), i128(1)},
				type = Flexible_Type{affinity = .Integer},
				unit = hir.Indeterminate_Unit.No_Unit,
			}
		}
	}

	arg, arg_is_expr := raw_arg.(hir.Expression)
	arg_type, arg_unit, arg_has_type := hir.type_and_unit(arg)

	_generic_len_error :: proc(
		ts: ^Translation_State,
		arg_span, full_span: common.Span,
	) -> hir.Expression {
		diagnostics.emit(
			.Argument_Type_Mismatch,
			arg_span,
			"len() can only be called on strings and 1D arrays/views",
		)
		return poison(ts, full_span)
	}

	if !arg_is_expr || !arg_has_type {
		return _generic_len_error(ts, arg_span, full_span)
	}

	#partial switch concrete in arg_type {
	case hir.Primitive_Type:
		if concrete != .String {
			return _generic_len_error(ts, arg_span, full_span)
		}
		call := new(hir.Intrinsic_Call_Expr, ts.output.allocator)
		call^ = {
			span      = full_span,
			intrinsic = "str_len",
			args      = slice.clone([]hir.Expression{arg}, ts.output.allocator),
			type      = hir.Primitive_Type.Int,
			unit      = hir.Indeterminate_Unit.No_Unit,
		}
		return hir.Expression(call)

	case ^hir.Fixed_Array_Type:
		if len(concrete.shape) != 1 {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_span,
				"this array has %d dimensions, so len() does not make sense",
				len(concrete.shape),
			)
			return hir.Expression(poison(ts, full_span))
		}

		return Comptime_Value {
			value = exact.Rat{i128(concrete.shape[0]), i128(1)},
			type = Flexible_Type{affinity = .Integer},
			unit = hir.Indeterminate_Unit.No_Unit,
		}

	case ^hir.Dynamic_Array_Type:
		field_of := new(hir.Field_Access_Expr, ts.output.allocator)
		field_of^ = {
			span = full_span,
			base = arg,
			field = common.Name{span = common.collapse_span_to_end(arg_span), id = "length"},
			type = hir.Primitive_Type.Int,
			unit = hir.Indeterminate_Unit.No_Unit,
		}
		return hir.Expression(field_of)

	case ^hir.View_Type:
		if concrete.dimensions != 1 {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_span,
				"this view has %d dimensions, so len() does not make sense",
				concrete.dimensions,
			)
			return hir.Expression(poison(ts, full_span))
		}

		field_of := new(hir.Field_Access_Expr, ts.output.allocator)
		field_of^ = {
			span = full_span,
			base = arg,
			field = common.Name{span = common.collapse_span_to_end(arg_span), id = "size"},
			type = hir.Primitive_Type.Int,
			unit = hir.Indeterminate_Unit.No_Unit,
		}
		return hir.Expression(field_of)
	case:
		return _generic_len_error(ts, arg_span, full_span)
	}
}


_eval_cap :: proc(
	ts: ^Translation_State,
	raw_arg: Eval_Result,
	arg_span, full_span: common.Span,
) -> hir.Expression {
	arg, arg_is_expr := raw_arg.(hir.Expression)
	arg_type, arg_unit, arg_has_type := hir.type_and_unit(arg)

	_, is_dynarray := arg_type.(^hir.Dynamic_Array_Type)

	if !arg_is_expr || !arg_has_type || !is_dynarray {
		diag := diagnostics.emit(
			.Argument_Type_Mismatch,
			arg_span,
			"cap() can only be called on a dynamic array",
		)
		if arg_has_type {
			diagnostics.note(diag, "the type of this expression is %s", arg_type)
		}
		return poison(ts, full_span)
	}

	field_of := new(hir.Field_Access_Expr, ts.output.allocator)
	field_of^ = {
		span = full_span,
		base = arg,
		field = common.Name{span = common.collapse_span_to_end(arg_span), id = "capacity"},
		type = hir.Primitive_Type.Int,
		unit = hir.Indeterminate_Unit.No_Unit,
	}
	return field_of
}


_eval_data_ptr :: proc(
	ts: ^Translation_State,
	raw_arg: Eval_Result,
	arg_span, full_span: common.Span,
) -> hir.Expression {
	arg, arg_is_expr := raw_arg.(hir.Expression)
	arg_type, arg_unit, arg_has_type := hir.type_and_unit(arg)

	if !arg_is_expr || !arg_has_type {
		diagnostics.emit(
			.Argument_Type_Mismatch,
			arg_span,
			"data_ptr() is only valid on runtime values",
		)
		return poison(ts, full_span)
	}

	_error :: proc(
		ts: ^Translation_State,
		arg_span, full_span: common.Span,
		arg_type: hir.Type,
	) -> hir.Expression {
		diag := diagnostics.emit(
			.Argument_Type_Mismatch,
			arg_span,
			"data_ptr() can only be called on strings, views, dynamic arrays, and Any",
		)
		diagnostics.note(diag, "the type of this expression is %s", arg_type)
		return poison(ts, full_span)
	}

	#partial switch concrete in arg_type {
	case hir.Primitive_Type:
		if concrete != .String && concrete != .Any {
			return _error(ts, arg_span, full_span, arg_type)
		}

	case ^hir.Dynamic_Array_Type, ^hir.View_Type:
	// nothing in particular to check here; all of these have a data pointer
	case:
		return _error(ts, arg_span, full_span, arg_type)
	}

	field_of := new(hir.Field_Access_Expr, ts.output.allocator)
	field_of^ = {
		span = full_span,
		base = arg,
		field = common.Name{span = common.collapse_span_to_end(arg_span), id = "data"},
		type = hir.Primitive_Type.RawPtr,
		unit = arg_unit,
	}
	return field_of
}

_eval_bitwise_binop :: proc(
	ts: ^Translation_State,
	op: common.Binary_Op,
	args: []_Argument,
	full_span: common.Span,
) -> Eval_Result {

	if len(args) != 2 {
		diagnostics.emit(
			.Call_Arity_Mismatch,
			full_span,
			"%s operator function takes 2 arguments, got %d",
			common.BINARY_OP_STRINGS[op],
			len(args),
		)
		return hir.Expression(poison(ts, full_span))
	}

	for arg in args {
		if arg.name != nil {
			diagnostics.emit(
				.Invalid_Named_Argument,
				full_span,
				"%s operator function does not take named arguments",
				common.BINARY_OP_STRINGS[op],
			)
			return hir.Expression(poison(ts, full_span))
		}
	}

	lhs := args[0].value
	lhs_type, lhs_unit, lhs_has_type := _type_and_unit(lhs)
	rhs := args[1].value
	rhs_type, rhs_unit, rhs_has_type := _type_and_unit(rhs)

	coerced_type, coerce_ok := coerce_flex_only(lhs_type, rhs_type, {affinity = .Unsigned_Integer})

	_, lhs_has_concrete_unit := lhs_unit.(units.Compound_Unit)
	_, rhs_has_concrete_unit := rhs_unit.(units.Compound_Unit)

	if lhs_has_concrete_unit || rhs_has_concrete_unit {
		diag := diagnostics.emit(
			.Invalid_Unit_Operation,
			full_span,
			"bitwise operations do not support values with units",
		)
		if lhs_has_concrete_unit {
			diagnostics.note(diag, "the left unit is %s", lhs_unit)
		}
		if rhs_has_concrete_unit {
			diagnostics.note(diag, "the right unit is %s", rhs_unit)
		}
		return hir.Expression(poison(ts, full_span))
	}

	#partial switch op {
	case .Bitwise_And, .Bitwise_Or, .Bitwise_Xor:
		if !coerce_ok {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				full_span,
				"%s requires both operands to be the same type",
				common.BINARY_OP_STRINGS[op],
			)
			diagnostics.note(diag, "got types %s and %s", lhs_type, rhs_type)
			return hir.Expression(poison(ts, full_span))
		}

	case .Bitwise_Rotate_Left, .Bitwise_Rotate_Right:
		if _, left_is_concrete := lhs_type.(hir.Type); !left_is_concrete {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				args[0].span,
				"%s requires the left operand to have a concrete type",
				common.BINARY_OP_STRINGS[op],
			)
			return hir.Expression(poison(ts, full_span))
		}
		fallthrough
	case .Bitwise_Shift_Left, .Bitwise_Shift_Right:
	case:
		unreachable()
	}

	if _, right_is_flex := rhs_type.(Flexible_Type); right_is_flex {
		if r_value, r_is_num := rhs.(Comptime_Value).value.(exact.Rat);
		   !r_is_num || exact.is_negative(r_value) {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				args[1].span,
				"%s requires the right operand to be a nonnegative integer",
				common.BINARY_OP_STRINGS[op],
			)
			return hir.Expression(poison(ts, full_span))
		}
	} else if is_signed(rhs_type) || !is_integer(rhs_type) {
		diagnostics.emit(
			.Argument_Type_Mismatch,
			args[1].span,
			"%s requires the right operand to be an unsigned integer",
			common.BINARY_OP_STRINGS[op],
		)
		return hir.Expression(poison(ts, full_span))
	}

	return _finish_eval_binop(
		ts,
		op,
		type = coerced_type,
		unit = hir.Indeterminate_Unit.No_Unit,
		lhs = lhs,
		rhs = rhs,
		full_span = full_span,
		left_span = args[0].span,
		right_span = args[1].span,
	)
}
