package analysis

import "base:runtime"
import "core:fmt"
import "core:reflect"
import "core:strings"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"

_eval_intrinsic_call :: proc(
	ts: ^Translation_State,
	callish: ^ast.Callish_Expr,
	callee: ^resolver.Builtin,
	scope: resolver.Scope,
) -> hir.Expression {
	arg_exprs, args_ok := _arg_list(ts, callish.args, scope)
	if !args_ok {
		return poison(ts, callish.span)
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
	case .Abs:
		if !_check_arity("abs", callish.span, arg_exprs, 1) {
			return poison(ts, callish.span)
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
		}

		once := new(hir.Evaluate_Once, ts.output.allocator)
		once^ = {
			expr = arg,
			key  = transmute(hir.Evaluate_Once_Key)once,
		}

		// FIXME: create some sort of evaluate-once construct that gets handled during MIR lowering
		// Without it, this behaves like a macro, i.e. evaluate the argument multiple times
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
		}
		return ternary

	case .PtrAdd:
		if !_check_arity("ptr_add", callish.span, arg_exprs, 2) {
			return poison(ts, callish.span)
		}

		base, base_is_expr := arg_exprs[0].value.(hir.Expression)
		base_type, base_unit, base_ok := hir.type_and_unit(base)

		if !base_is_expr || !base_ok || !is_pointer(base_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of ptr_add must be a pointer",
			)
			if base_ok {
				diagnostics.note(diag, "the type of this expression is %s", base_type)
			}
			return poison(ts, callish.span)
		}

		offset, offset_is_expr := arg_exprs[1].value.(hir.Expression)
		offset_type, _, offset_ok := hir.type_and_unit(offset)

		if !offset_is_expr || !offset_ok || !is_integer(offset_type) {
			diag := diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[1].span,
				"second argument of ptr_add must be an integer",
			)
			if offset_ok {
				diagnostics.note(diag, "the type of this expression is %s", offset_type)
			}
			return poison(ts, callish.span)
		}

		ptr_add := new(hir.Ptr_Add_Expr, ts.output.allocator)
		ptr_add^ = {
			span   = callish.span,
			ptr    = base,
			offset = offset,
			type   = base_type,
			unit   = base_unit,
		}
		return ptr_add

	case .PtrCast:
		if !_check_arity("ptr_cast", callish.span, arg_exprs, 2) {
			return poison(ts, callish.span)
		}

		new_type, type_ok := util.chain_extract(arg_exprs[0].value, hir.Expression, hir.Type)
		if !type_ok || !is_pointer(new_type) {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of ptr_cast must be a pointer type",
			)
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
		}

		return _eval_cast(ts, new_type, ptr, callish.span, hir.span(ptr), .Pointer)

	case .Transmute:
		if !_check_arity("transmute", callish.span, arg_exprs, 2) {
			return poison(ts, callish.span)
		}

		new_type, type_ok := util.chain_extract(arg_exprs[0].value, hir.Expression, hir.Type)
		if !type_ok || !is_pointer(new_type) {
			diagnostics.emit(
				.Argument_Type_Mismatch,
				arg_exprs[0].span,
				"first argument of ptr_cast must be a pointer type",
			)
		}

		// TODO: check that the new type is the same size as the value's type
		_eval_cast(ts, new_type, arg_exprs[1].value, callish.span, arg_exprs[1].span, .Transmute)
	}

	fmt.panicf(
		"NOT IMPLEMENTED: intrinsic callable core::%s.%s (#%d: .%s)",
		resolver.BUILTIN_NAMESPACE_PACKAGES[callee.namespace].path,
		callee.name,
		callee.id,
		callee.id,
	)
}
