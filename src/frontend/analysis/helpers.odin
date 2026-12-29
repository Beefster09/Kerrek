package analysis

import "core:fmt"

import "../../common"
import "../../common/exact"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"

init_formatters :: proc() {
	fmt.register_user_formatter(ast.Qualified_Name, ast.fmt_qualname)
	fmt.register_user_formatter(Comptime_Type, fmt_comptime_type)
	fmt.register_user_formatter(hir.Type, fmt_realized_type)
}

resolve :: proc {
	resolve_name,
	resolve_qualname,
}

resolve_name :: proc(
	ts: ^Translation_State,
	scope: resolver.Scope,
	name: common.Name,
) -> resolver.Symbol {
	resolved := resolver.lookup(scope, name.id)
	if resolved != nil {
		ensure_toplevel_symbol_processed(ts, resolved)
	} else {
		diagnostics.emit(.Unresolved_Name, name.span, "'%s' could not be resolved", name.id)
	}
	return resolved
}

resolve_qualname :: proc(
	ts: ^Translation_State,
	scope: resolver.Scope,
	name: ast.Qualified_Name,
) -> resolver.Symbol {
	resolved := resolver.resolve(scope, name)
	if resolved != nil {
		ensure_toplevel_symbol_processed(ts, resolved)
	} else {
		diagnostics.emit(.Unresolved_Name, name.span, "'%s' could not be resolved", name)
	}
	return resolved
}

poison :: proc(ts: ^Translation_State, span: common.Span) -> ^hir.Poison {
	p := new(hir.Poison, ts.output.allocator)
	p.span = span
	return p
}

is_poison :: proc {
	_expr_is_poison,
}

_expr_is_poison :: proc(expr: hir.Expression) -> bool {
	_, is_poison := expr.(^hir.Poison)
	return is_poison
}

ensure_once :: proc {
	_eval_res_ensure_once,
	_realized_ensure_once,
}

_eval_res_ensure_once :: proc(ts: ^Translation_State, res: Eval_Result) -> Eval_Result {
	if expr, ok := res.(hir.Expression); ok {
		return _realized_ensure_once(ts, expr)
	}
	return res
}

_realized_ensure_once :: proc(ts: ^Translation_State, expr: hir.Expression) -> hir.Expression {
	if once, already_once := expr.(^hir.Evaluate_Once); already_once {
		return once
	}
	once := new(hir.Evaluate_Once, ts.output.allocator)
	once^ = {
		expr = expr,
		key  = transmute(hir.Evaluate_Once_Key)once,
	}
	return once
}

eval_const_int :: proc(
	ts: ^Translation_State,
	expr: ast.Expression,
	scope: resolver.Scope,
	strict := true,
) -> (
	int,
	bool,
) {
	if evaluated, is_const := evaluate(ts, expr, scope, hir.Primitive_Type.Int).(Comptime_Value);
	   is_const {
		if strict {
			// TODO: check that the type of the expression is sufficiently int-ish
		}
		if value, ok := evaluated.value.(exact.Rat); ok {
			intval, ok := exact.to_int(value, int)
			if !ok {
				diagnostics.emit(
					.Cannot_Materialize_Value,
					ast.span(expr),
					"this expression does not evaluate to an integer",
				)
				return 0, false
			}

			return intval, true
		} else {
			diagnostics.emit(
				.Cannot_Materialize_Value,
				ast.span(expr),
				"this expression is not numeric",
			)
		}
	} else {
		diagnostics.emit(
			.Cannot_Materialize_Value,
			ast.span(expr),
			"this expression is not known at compile time",
		)
	}

	return 0, false
}

extract_const_int :: proc(eres: Eval_Result, span: common.Span) -> (int, bool) {
	if evaluated, is_const := eres.(Comptime_Value); is_const {
		if value, ok := evaluated.value.(exact.Rat); ok {
			intval, ok := exact.to_int(value, int)
			if !ok {
				diagnostics.emit(
					.Cannot_Materialize_Value,
					span,
					"this expression does not evaluate to an integer",
				)
				return 0, false
			}

			return intval, true
		} else {
			diagnostics.emit(.Cannot_Materialize_Value, span, "this expression is not numeric")
		}
	} else {
		diagnostics.emit(
			.Cannot_Materialize_Value,
			span,
			"this expression is not known at compile time",
		)
	}

	return 0, false
}

eval_const_str :: proc(
	ts: ^Translation_State,
	expr: ast.Expression,
	scope: resolver.Scope,
	strict := true,
) -> (
	string,
	bool,
) {
	if evaluated, is_const := evaluate(
		   ts,
		   expr,
		   scope,
		   hir.Primitive_Type.String,
	   ).(Comptime_Value); is_const {
		if strict {
			// TODO: check that the type of the expression is sufficiently string-ish
		}
		if value, ok := evaluated.value.(string); ok {
			return value, true
		} else {
			diagnostics.emit(
				.Cannot_Materialize_Value,
				ast.span(expr),
				"this expression does not evaluate to a string",
			)
		}
	} else {
		diagnostics.emit(
			.Cannot_Materialize_Value,
			ast.span(expr),
			"this expression is not known at compile time",
		)
	}

	return "", false
}


eval_type_arg :: proc(
	ts: ^Translation_State,
	expr: ast.Expression,
	scope: resolver.Scope,
) -> hir.Type {
	if evaluated, is_const := evaluate(ts, expr, scope, hir.Primitive_Type.Int).(hir.Expression);
	   is_const {
		if type, ok := evaluated.(hir.Type); ok {
			return type
		} else {
			diagnostics.emit(
				.Invalid_Type_Argument,
				ast.span(expr),
				"this expression is not a type",
			)
		}
	} else {
		diagnostics.emit(
			.Invalid_Type_Argument,
			ast.span(expr),
			"this expression is not known at compile time",
		)
	}

	return nil
}
