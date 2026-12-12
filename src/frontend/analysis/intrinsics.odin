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
					.Call_Arity_Mismatch,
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

	case .PtrAdd:
		if !_check_arity("ptr_add", callish.span, arg_exprs, 3) {
			return poison(ts, callish.span)
		}

	case .PtrCast:
		if !_check_arity("ptr_cast", callish.span, arg_exprs, 2) {
			return poison(ts, callish.span)
		}

	case .Transmute:
		if !_check_arity("transmute", callish.span, arg_exprs, 2) {
			return poison(ts, callish.span)
		}

	}

	fmt.panicf(
		"NOT IMPLEMENTED: intrinsic callable core::%s.%s (#%d: .%s)",
		resolver.BUILTIN_NAMESPACE_PACKAGES[callee.namespace].path,
		callee.name,
		callee.id,
		callee.id,
	)
}
