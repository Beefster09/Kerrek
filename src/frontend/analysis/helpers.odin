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

eval_const_int :: proc(
	ts: ^Translation_State,
	expr: ast.Expression,
	scope: resolver.Scope,
	strict := true,
) -> (
	int,
	bool,
) {
	switch evaluated in evaluate(ts, expr, scope, hir.Primitive_Type.Int) {
	case Comptime_Value:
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
	case hir.Expression, ^resolver.Import:
		diagnostics.emit(
			.Cannot_Materialize_Value,
			ast.span(expr),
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
	switch evaluated in evaluate(ts, expr, scope, hir.Primitive_Type.String) {
	case Comptime_Value:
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
	case hir.Expression, ^resolver.Import:
		diagnostics.emit(
			.Cannot_Materialize_Value,
			ast.span(expr),
			"this expression is not known at compile time",
		)
	}

	return "", false
}
