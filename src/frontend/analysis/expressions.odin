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
import "../units"

Untyped_Nil :: common.Untyped_Nil
Untyped_Zero :: common.Untyped_Zero
Comptime_Value :: resolver.Comptime_Value
Comptime_Type :: resolver.Comptime_Type
Flexible_Type :: resolver.Flexible_Type
Flexible_Affinity :: resolver.Flexible_Affinity
Placeholder :: struct {}

Eval_Result :: union {
	Placeholder,
	Comptime_Value,
	hir.Expression,
	^resolver.Import,
	^resolver.Builtin,
}

INT64_DECIMAL_DIGITS :: 18

infer_type :: proc(evaluated_type: Comptime_Type, span: common.Span) -> (hir.Type, bool) {
	switch typ in evaluated_type {
	case Flexible_Type:
		switch typ.affinity {
		case .Integer:
			return hir.Primitive_Type.Int, true
		case .Unsigned_Integer:
			return hir.Primitive_Type.UInt64, true
		case .Decimal:
			dec := hir.Fixed_Decimal {
				digits    = u8(typ.digits),
				scale     = i8(typ.scale),
				flags     = {.Inferred},
				magnitude = f32(typ.digits),
			}
			if dec.digits > INT64_DECIMAL_DIGITS {
				diagnostics.emit(
					.Large_Decimal,
					span,
					"this expression is inferred as Decimal(%d, %d) and may be slower than expected",
				)
			}
			return dec, true
		case .Binary_Float:
			return hir.Primitive_Type.Real64, true
		case .Boolean:
			return hir.Primitive_Type.Boolean, true
		case .String:
			return hir.Primitive_Type.String, true
		case .Rune:
			return hir.Primitive_Type.Rune, true
		case .Byte:
			return hir.Primitive_Type.Byte, true
		case .Rational, .Nil, .Any_Zero:
			diagnostics.emit(
				.Cannot_Infer_Type,
				span,
				"no singular type can be inferred from this expression",
			)
			return nil, false
		}
	case hir.Type:
		return typ, true
	}
	return nil, false
}

build_expr :: proc(
	ts: ^Translation_State,
	expr: ast.Expression,
	scope: resolver.Scope,
	type_hint: hir.Type = nil,
) -> (
	hir.Expression,
	bool,
) {
	switch result in evaluate(ts, expr, scope, type_hint) {
	case Comptime_Value:
		return materialize_value(ts, result, ast.span(expr), type_hint)
	case hir.Expression:
		return result, true
	case ^resolver.Import:
		diagnostics.emit(.Symbol_Not_Value, ast.span(expr), "imports are not valid as values")
	case ^resolver.Builtin:
		diagnostics.emit(
			.Symbol_Not_Value,
			ast.span(expr),
			"%ss are not valid as values",
			result.kind,
		)
	case Placeholder:
		diagnostics.emit(
			.Symbol_Not_Value,
			ast.span(expr),
			"_ cannot be used where a concrete value is required",
		)
	}

	return nil, false
}

evaluate :: proc(
	ts: ^Translation_State,
	node: ast.Expression,
	scope: resolver.Scope,
	type_hint: hir.Type = nil,
) -> Eval_Result {
	_not_implemented :: proc(ts: ^Translation_State, node: $S) -> hir.Expression {
		diagnostics.emit(
			.Not_Implemented,
			node.span,
			"evaluation not yet implemented for %T",
			node,
		)
		return poison(ts, node.span)
	}

	switch node in node {
	case ^ast.Simple_Literal_Expr:
		switch value in node.value {
		case exact.Rat:
			panic("simple literal expression contained a rational")
		case string:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .String},
				unit = .No_Unit,
			}
		case rune:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .Rune},
				unit = .No_Unit,
			}
		case byte:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .Byte},
				unit = .No_Unit,
			}
		case bool:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .Boolean},
				unit = .No_Unit,
			}
		case Untyped_Nil:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .Nil},
				unit = .No_Unit,
			}
		case Untyped_Zero:
			return Comptime_Value {
				value = value,
				type = Flexible_Type{affinity = .Any_Zero},
				unit = .No_Unit,
			}
		}

	case ^ast.Scalar_Literal_Expr:
		affinity: Flexible_Affinity

		switch node.format {
		case .Decimal_Integer:
			affinity = .Integer
		case .Decimal:
			affinity = .Decimal
		case .Float, .Hex_Float:
			affinity = .Binary_Float
		case .Hex_Integer, .Octal_Integer, .Binary_Integer:
			affinity = .Unsigned_Integer
		}

		out_unit: hir.Realized_Unit
		if unit, ok := get_canonical_unit(ts, node.unit, scope, ts.allocator); ok {
			out_unit = unit
		} else {
			out_unit = .Flexible
		}

		return Comptime_Value {
			value = exact.clone(node.value, ts.output.allocator),
			type = Flexible_Type{affinity = affinity, digits = node.digits, scale = node.scale},
			unit = out_unit,
		}

	case ^ast.Binop_Expr:
		return _eval_binop(ts, node, scope, type_hint)

	case ^ast.Unary_Expr:
		return _eval_unary(ts, node, scope, type_hint)

	case ^ast.Name_Expr:
		return _eval_name_expr(ts, node, scope)

	case ^ast.Field_Access_Expr:
		return _eval_field_access(ts, node, scope)

	case ^ast.Index_Expr:
		return _eval_index_expr(ts, node, scope)

	case ^ast.Callish_Expr:
		return _eval_callish_expr(ts, node, scope)

	case ^ast.Dereference_Expr:
		switch ptr in evaluate(ts, node.expr, scope) {
		case Comptime_Value:
			diagnostics.emit(
				.Not_Dereferenceable,
				ast.span(node.expr),
				"compile-time-known values cannot be dereferenced",
			)
		case hir.Expression:
			if psn, is_poison := ptr.(^hir.Poison); is_poison {
				psn.span = node.span
				return hir.Expression(psn)
			}
			type, unit, ok := hir.type_and_unit(ptr)
			if ptr_type, is_ptr := underlying_type(type).(^hir.Pointer_Type); is_ptr {
				deref := new(hir.Dereference_Expr, ts.output.allocator)
				deref^ = {
					span = node.span,
					expr = ptr,
					type = ptr_type.to,
					unit = unit,
				}
				return hir.Expression(deref)
			}
			diagnostics.emit(
				.Not_Dereferenceable,
				ast.span(node.expr),
				"values of type %s cannot be dereferenced",
				type,
			)
		case ^resolver.Import:
			diagnostics.emit(
				.Not_Dereferenceable,
				ast.span(node.expr),
				"imports cannot be dereferenced",
			)
		case ^resolver.Builtin:
			diagnostics.emit(
				.Not_Dereferenceable,
				ast.span(node.expr),
				"builtins cannot be dereferenced",
			)
		case Placeholder:
			diagnostics.emit(.Not_Dereferenceable, ast.span(node.expr), "_ cannot be dereferenced")
		}
		return hir.Expression(poison(ts, node.span))

	case ^ast.Unit_Reinterpret_Expr:
		new_unit: hir.Realized_Unit
		switch unit in node.new_unit {
		case ^ast.No_Unit:
			new_unit = hir.Indeterminate_Unit.No_Unit
		case ^ast.Flexible_Unit:
			diagnostics.emit(
				.Invalid_Unit_Reinterpretation,
				unit.span,
				"cannot reinterpret units as flexible",
			)
		case ^ast.Inferred_Unit:
			// might be a panic("unreachable")
			diagnostics.emit(
				.Invalid_Unit_Reinterpretation,
				node.span,
				"inferred units are not valid for unit reinterpret expressions",
			)
		case ^ast.Compound_Unit:
			new_unit = get_canonical_unit(ts, unit, scope, ts.allocator) or_else nil
		}

		if new_unit == nil {
			return hir.Expression(poison(ts, node.span))
		}

		switch result in evaluate(ts, node.expr, scope, type_hint) {
		case Comptime_Value:
			return Comptime_Value{value = result.value, type = result.type, unit = new_unit}
		case hir.Expression:
			if type, _, ok := hir.type_and_unit(result); ok {
				expr := new(hir.Unit_Reinterpret_Expr, ts.output.allocator)
				expr^ = {
					span = node.span,
					type = type,
					unit = new_unit,
					expr = result,
				}
				return hir.Expression(expr)
			} else {
				diagnostics.emit(
					.Expected_Single_Value,
					ast.expression_span(node.expr),
					"this expression does not return a value",
				)
			}
		case ^resolver.Import:
			diagnostics.emit(
				.Symbol_Not_Value,
				node.span,
				"this is an import, which is not a valid value",
			)
		case ^resolver.Builtin:
			panic("TODO: reinterpret unit as (builtin)")
		case Placeholder:
			diagnostics.emit(
				.Symbol_Not_Value,
				node.span,
				"_ cannot be used as the subject of a unit reinterpretation",
			)
		}

		return hir.Expression(poison(ts, node.span))

	case ^ast.Placeholder_Expr:
		return Placeholder{}
	case ^ast.Typed_Zero_Expr:
		return _not_implemented(ts, node)
	case ^ast.Implicit_Enum_Expr:
		return _not_implemented(ts, node)
	case ^ast.Move_Expr:
		return _not_implemented(ts, node)
	case ^ast.Address_Of_Expr:
		return _not_implemented(ts, node)
	case ^ast.Cast_Expr:
		type, type_ok := build_type(ts, node.to, scope)
		if !type_ok {
			return hir.Expression(poison(ts, node.span))
		}
		value := evaluate(ts, node.expr, scope, type)

		return _eval_cast(ts, type, value, node.span, ast.span(node.expr))
	case ^ast.Unit_Conversion_Expr:
		return _not_implemented(ts, node)
	case ^ast.Aggregate_Expr:
		return _not_implemented(ts, node)
	case ^ast.Recover_Expr:
		return _not_implemented(ts, node)
	case ^ast.Block:
		return _not_implemented(ts, node)
	case ast.Type_Expression:
		type, type_ok := build_type(ts, node, scope)
		if !type_ok {
			return hir.Expression(poison(ts, ast.span(node)))
		}
		return hir.Expression(type)
	}

	panic("unreachable")
}

_eval_name_expr :: proc(
	ts: ^Translation_State,
	node: ^ast.Name_Expr,
	scope: resolver.Scope,
) -> Eval_Result {
	return _eval_symbol(ts, resolve(ts, scope, node.name), node.span, node.name)
}

_eval_symbol :: proc(
	ts: ^Translation_State,
	symbol: resolver.Symbol,
	span: common.Span,
	name: common.Name,
) -> Eval_Result {
	var_expr :: #force_inline proc(
		ts: ^Translation_State,
		symbol: $S,
		span: common.Span,
	) -> hir.Expression {
		if symbol.hir == nil {
			fmt.assertf(
				symbol.state != .Unseen,
				"symbol '%s' should have already been processed",
				symbol.name,
			)
			diag := diagnostics.emit(
				.Incomplete_Resolution,
				span,
				"this symbol does not appear to be linked to a variable",
			)
			diagnostics.note(diag, "this may be a compiler bug")
			return poison(ts, span)
		}
		expr := new(hir.Var_Expr, ts.output.allocator)
		expr^ = {
			span       = span,
			references = symbol.hir,
			type       = symbol.hir.type,
			unit       = symbol.hir.unit,
		}
		return expr
	}

	switch resolved in symbol {
	case ^resolver.Constant:
		if resolved.state == .Done {
			return resolved.value
		} else {
			return hir.Expression(poison(ts, span))
		}

	case ^resolver.Local_Variable:
		return var_expr(ts, resolved, span)
	case ^resolver.Global_Variable:
		return var_expr(ts, resolved, span)
	case ^resolver.Formal_Parameter:
		return var_expr(ts, resolved, span)
	case ^resolver.Base_Unit:
		return Comptime_Value {
			value = exact.RAT_ONE,
			type = Flexible_Type{affinity = .Integer, scale = 0},
			unit = units.base_unit(resolved.id),
		}

	case ^resolver.Unit_Alias:
		if resolved.canonical != nil {
			return Comptime_Value {
				value = exact.RAT_ONE,
				type = Flexible_Type{affinity = .Integer, scale = 0},
				unit = resolved.canonical,
			}
		} else {
			return hir.Expression(poison(ts, span))
		}

	case ^resolver.Function:
		func_expr := new(hir.Static_Func_Expr, ts.output.allocator)
		func_expr^ = {
			span = span,
			func = resolved.hir,
		}

		return hir.Expression(func_expr)
	case ^resolver.Foreign_Function:
		func_expr := new(hir.Static_Func_Expr, ts.output.allocator)
		func_expr^ = {
			span = span,
			func = resolved.hir,
		}

		return hir.Expression(func_expr)
	case ^resolver.Type_Alias:
		return hir.Expression(hir.Type(resolved.hir))
	case ^resolver.Distinct_Type:
		return hir.Expression(hir.Type(resolved.hir))
	case ^resolver.Struct_Type:
		return hir.Expression(hir.Type(resolved.hir))
	case ^resolver.Enum_Type:
		return hir.Expression(hir.Type(resolved.hir))
	case ^resolver.Interface_Type:
		return hir.Expression(hir.Type(resolved.hir))
	case ^resolver.Interface_Impl:
		panic("TODO: interface impls in name expressions")
	case ^resolver.Import:
		return resolved
	case ^resolver.Builtin:
		switch resolved.kind {
		case .Primitive_Type:
			if prim, ok := _primitive_type_from_builtin(resolved); ok {
				return hir.Expression(hir.Type(prim))
			}
			fmt.panicf("could not resolve primitive type: %s", resolved.name)
		case .Parametric_Type, .Variable, .Callable:
			return resolved
		case .Annotation:
			diag := diagnostics.emit(
				.Symbol_Not_Value,
				name.span,
				"'%s' references a builtin annotation, which is not valid anywhere in an expression context",
				name.id,
			)
		}

	case ^resolver.Annotation, ^resolver.Capability:
		diag := diagnostics.emit(
			.Symbol_Not_Value,
			name.span,
			"'%s' references a %T, which is not valid anywhere in an expression context",
			name.id,
			reflect.get_union_variant(resolved),
		)
		if name_span, ok := resolver.span_of_name(resolved); ok {
			diagnostics.reference(diag, name_span, "defined here")
		}
	}

	// no diagnostic message required for nil; was already emitted by resolve proc

	return hir.Expression(poison(ts, span))
}

_eval_field_access :: proc(
	ts: ^Translation_State,
	node: ^ast.Field_Access_Expr,
	scope: resolver.Scope,
) -> Eval_Result {
	switch base in evaluate(ts, node.base, scope) {
	case Comptime_Value:
		diagnostics.emit(
			.Invalid_Field_Access,
			node.field.span,
			"compile-time constants do not have fields",
		)

	case hir.Expression:
		type, _, ok := hir.type_and_unit(base)
		if !ok {
			if _, is_poison := base.(^hir.Poison); !is_poison {
				diagnostics.emit(
					.TBD,
					hir.span(base),
					"field access is not possible on expressions which do not return values",
				)
			}
			return hir.Expression(poison(ts, node.span))
		}

		_access_field :: proc(
			ts: ^Translation_State,
			base: hir.Expression,
			base_type: hir.Type,
			node: ^ast.Field_Access_Expr,
			deref_count: int = 0,
		) -> hir.Expression {
			switch type in base_type {
			case ^hir.Struct_Type:
				for sfield in type.fields {
					if sfield.name.id == node.field.id {
						fa := new(hir.Field_Access_Expr, ts.output.allocator)
						fa^ = {
							span  = node.span,
							type  = sfield.type,
							unit  = sfield.unit,
							base  = base,
							field = node.field,
						}
						return fa
					}
				}

				diagnostics.emit(
					.Invalid_Field_Access,
					node.field.span,
					"field '%s' does not exist on struct %s",
					node.field.id,
					type.name.id,
				)
			case ^hir.Enum_Type:
				panic("TODO: enum field access? does it even make sense?")
			case ^hir.Distinct_Type:
				return _access_field(ts, base, type.underlying, node, deref_count)
			case ^hir.Interface:
				panic("TODO: hir syntactic sugar on interface field access and calls")
			case ^hir.Fixed_Array_Type:
				panic("TODO: xyzw access and swizzles on 1D arrays up to length 4")
			case ^hir.Optional_Type:
				panic("TODO: field access on optionals")
			case ^hir.Pointer_Type:
				if deref_count >= 1 {
					diag := diagnostics.emit(
						.Invalid_Field_Access,
						node.field.span,
						"implicit field access through a pointer is only allowed one layer deep",
					)
					type, _, _ := hir.type_and_unit(base)
					diagnostics.reference(
						diag,
						hir.span(base),
						"base expression has type %s",
						type,
					)
					return nil
				}
				_, unit, _ := hir.type_and_unit(base)
				deref := new(hir.Dereference_Expr, ts.output.allocator)
				deref^ = {
					span = hir.span(base),
					expr = base,
					type = type.to,
					unit = unit,
				}
				return _access_field(ts, deref, type.to, node, deref_count + 1)

			case ^hir.Tagged_Type:
				return _access_field(ts, base, type.base, node, deref_count)

			case hir.Primitive_Type:
				#partial switch type {
				case .Any:
					panic("TODO: fields on Any")
				case .AnyDecimal:
					panic("TODO: fields on AnyDecimal")
				}
			case hir.Fixed_Decimal,
			     ^hir.Generic_Type,
			     ^hir.Func_Type,
			     ^hir.Dynamic_Array_Type,
			     ^hir.View_Type,
			     ^hir.Map_Type:
			}

			diagnostics.emit(
				.Invalid_Field_Access,
				ast.span(node.base),
				"field access not allowed on expressions of type %s",
				base_type,
			)

			return nil
		}

		fa := _access_field(ts, base, type, node)
		if fa != nil {
			return fa
		}

	case ^resolver.Import:
		if symbol, defined := base.pkg.defined_symbols[node.field.id]; defined {
			err := ensure_toplevel_symbol_processed(ts, symbol)
			if err == nil {
				return _eval_symbol(ts, symbol, node.span, node.field)
			} else {
				diagnostics.emit(
					.Incomplete_Resolution,
					node.field.span,
					"'%s', as defined by imported package '%s', could not be fully processed",
					node.field.id,
					base.namespace.id,
				)
			}
		} else {
			diagnostics.emit(
				.Unresolved_Name,
				node.field.span,
				"'%s' is not a defined symbol of imported package '%s'",
				node.field.id,
				base.namespace.id,
			)
		}

	case ^resolver.Builtin:
		diagnostics.emit(
			.Unresolved_Name,
			node.field.span,
			"'%s' is not a defined symbol of builtin '%s'",
			node.field.id,
			base.name,
		)

	case Placeholder:
		diagnostics.emit(.Unresolved_Name, node.field.span, "_ does not have fields")
	}

	return hir.Expression(poison(ts, node.span))
}

_eval_index_expr :: proc(
	ts: ^Translation_State,
	node: ^ast.Index_Expr,
	scope: resolver.Scope,
) -> Eval_Result {
	_eval_arguments :: proc(
		ts: ^Translation_State,
		collection: hir.Expression,
		num_dimensions: int,
		src: []ast.Index_Argument,
		scope: resolver.Scope,
	) -> (
		result: []hir.Index_Argument,
		slice_count: int,
		all_ok: bool,
	) {
		all_ok = true

		concrete_dims_count := 0
		first_spread: ^ast.Dimension_Spread

		for arg, i in src {
			if spread, is_spread := arg.(^ast.Dimension_Spread); is_spread {
				if first_spread == nil {
					first_spread = spread
				} else {
					diag := diagnostics.emit(
						.Invalid_Dimension_Spread,
						spread.span,
						"dimension spreads are only allowed once in an index expression",
					)
					diagnostics.reference(
						diag,
						first_spread.span,
						"a dimension spread was previously encountered here",
					)
					return nil, 0, false
				}
			} else {
				concrete_dims_count += 1
			}
		}

		if concrete_dims_count > num_dimensions {
			diag := diagnostics.emit(
				.Index_Dimension_Mismatch,
				common.merge_spans(ast.span(src[0]), ast.span(src[len(src) - 1])),
				"too many index arguments were given here",
			)
			diagnostics.note(
				diag,
				"expected %d arguments, got %d",
				num_dimensions,
				concrete_dims_count,
				label = "detail",
				disposition = .Negative,
			)
			return nil, 0, false
		} else if first_spread == nil && concrete_dims_count < num_dimensions {
			diag := diagnostics.emit(
				.Index_Dimension_Mismatch,
				common.merge_spans(ast.span(src[0]), ast.span(src[len(src) - 1])),
				"not enough index arguments were given here",
			)
			diagnostics.note(
				diag,
				"expected %d arguments, got %d",
				num_dimensions,
				concrete_dims_count,
				label = "detail",
				disposition = .Negative,
			)
			return nil, 0, false
		}

		result = make([]hir.Index_Argument, num_dimensions, ts.output.allocator)

		_build_arg :: proc(
			ts: ^Translation_State,
			expr: ast.Expression,
			scope: resolver.Scope,
		) -> (
			hir.Expression,
			bool,
		) {
			switch result in evaluate(ts, expr, scope) {
			case Comptime_Value:
				if is_integer(result.type) {
					value, ok := materialize_value(
						ts,
						result,
						ast.span(expr),
						hir.Primitive_Type.Int,
					)
					if !ok {
						return poison(ts, ast.span(expr)), false
					}
					return ensure_is_type(ts, value, hir.Primitive_Type.Int)
				}
				diag := diagnostics.emit(
					.Argument_Type_Mismatch,
					ast.span(expr),
					"expected this expression to have an integer type",
				)
				diagnostics.note(
					diag,
					"this evaluated to %v with type %s",
					reflect.get_union_variant(result.value),
					result.type,
				)
			case hir.Expression:
				type, _, ok := hir.type_and_unit(result)
				if is_integer(type) {
					return ensure_is_type(ts, result, hir.Primitive_Type.Int)
				}

				diag := diagnostics.emit(
					.Argument_Type_Mismatch,
					ast.span(expr),
					"expected this expression to have an integer type",
				)
				diagnostics.note(diag, "this expression has type %s", type)
			case ^resolver.Import:
				diagnostics.emit(
					.Symbol_Not_Value,
					ast.span(expr),
					"imports are not valid as indexes",
				)
			case ^resolver.Builtin:
				diagnostics.emit(
					.Symbol_Not_Value,
					ast.span(expr),
					"%ss are not valid as indexes",
					result.kind,
				)
			case Placeholder:
				diagnostics.emit(
					.Symbol_Not_Value,
					ast.span(expr),
					"_ cannot be used where a concrete value is required",
				)
			}

			return nil, false
		}

		dest_idx := 0
		for src_arg_raw, src_idx in src {
			switch src_arg in src_arg_raw {
			case ast.Expression:
				arg, ok := _build_arg(ts, src_arg, scope)
				all_ok &&= ok
				result[dest_idx] = arg
				dest_idx += 1

			case ^ast.Index_Slice:
				arg := new(hir.Index_Slice, ts.output.allocator)
				arg.span = src_arg.span

				ok: bool
				if src_arg.start != nil {
					arg.start, ok = _build_arg(ts, src_arg.start, scope)
					all_ok &&= ok
				} else {
					arg.start = materialize_primitive(ts, 0, src_arg.span)
				}

				if src_arg.end != nil {
					arg.end, ok = _build_arg(ts, src_arg.end, scope)
					all_ok &&= ok
				} else {
					assert(src_idx == 0 && num_dimensions == 1, "TODO: dimension lengths")
					length := _eval_len(ts, collection, src_arg.span, hir.span(collection))
					ok: bool
					arg.end, ok = materialize_expression(
						ts,
						length,
						hir.span(collection),
						hir.Type(hir.Primitive_Type.Int),
					)
					all_ok &&= ok
				}

				if src_arg.step != nil {
					arg.step, ok = _build_arg(ts, src_arg.step, scope)
					all_ok &&= ok
				} else {
					arg.step = materialize_primitive(ts, 1, src_arg.span)
				}

				result[dest_idx] = arg
				slice_count += 1
				dest_idx += 1

			case ^ast.Dimension_Spread:
				// Already established:
				// - this is the only spread in the entire expression
				// - there are not too many index arguments
				spread_size := num_dimensions - concrete_dims_count

				if spread_size > 0 {
					for _ in 0 ..< spread_size {
						arg := new(hir.Index_Slice, ts.output.allocator)
						arg^ = {
							span = src_arg.span,
							step = materialize_primitive(ts, 1, src_arg.span),
						}
						result[dest_idx] = arg
						dest_idx += 1
					}
				}
				slice_count += spread_size
			}
		}

		return
	}

	_select_index :: proc(
		ts: ^Translation_State,
		collection: hir.Expression,
		collection_type: hir.Type,
		node: ^ast.Index_Expr,
		scope: resolver.Scope,
	) -> ^hir.Index_Expr {
		switch type in collection_type {
		case hir.Primitive_Type:
			if type == .String {
				args, slice_count, ok := _eval_arguments(ts, collection, 1, node.args, scope)
				if !ok {
					return nil
				}

				idx_expr := new(hir.Index_Expr)
				idx_expr^ = {
					span       = node.span,
					collection = collection,
					args       = args,
					type       = hir.Primitive_Type.Byte if slice_count == 0 else hir.Primitive_Type.String, // or should this be Rune ?
				}
				return idx_expr
			}

		case ^hir.Fixed_Array_Type:
			args, slice_count, ok := _eval_arguments(
				ts,
				collection,
				len(type.shape),
				node.args,
				scope,
			)
			if !ok {
				return nil
			}

			result_type: hir.Type
			if slice_count == 0 {
				result_type = type.elem
			} else {
				view := new(hir.View_Type)
				view^ = {
					elem       = type.elem,
					dimensions = slice_count,
					ownership  = .Borrow,
				}
				result_type = view
			}

			idx_expr := new(hir.Index_Expr)
			idx_expr^ = {
				span       = node.span,
				collection = collection,
				args       = args,
				type       = result_type,
			}
			return idx_expr

		case ^hir.Dynamic_Array_Type:
			args, slice_count, ok := _eval_arguments(ts, collection, 1, node.args, scope)
			if !ok {
				return nil
			}

			result_type: hir.Type
			if slice_count == 0 {
				result_type = type.elem
			} else {
				view := new(hir.View_Type)
				view^ = {
					elem       = type.elem,
					dimensions = slice_count,
					ownership  = .Borrow,
				}
				result_type = view
			}

			idx_expr := new(hir.Index_Expr)
			idx_expr^ = {
				span       = node.span,
				collection = collection,
				args       = args,
				type       = result_type,
			}
			return idx_expr

		case ^hir.View_Type:
			args, slice_count, ok := _eval_arguments(
				ts,
				collection,
				type.dimensions,
				node.args,
				scope,
			)
			if !ok {
				return nil
			}

			result_type: hir.Type
			if slice_count == 0 {
				result_type = type.elem
			} else {
				view := new(hir.View_Type)
				view^ = {
					elem       = type.elem,
					dimensions = slice_count,
					ownership  = .Borrow,
				}
				result_type = view
			}

			idx_expr := new(hir.Index_Expr)
			idx_expr^ = {
				span       = node.span,
				collection = collection,
				args       = args,
				type       = result_type,
			}
			return idx_expr

		case ^hir.Map_Type:
			if len(node.args) == 1 {
				if src_arg, is_expr := node.args[0].(ast.Expression); is_expr {
					arg, ok := build_expr(ts, src_arg, scope, type.key)
					if !ok {
						return nil
					}
					args := make([]hir.Index_Argument, 1, ts.output.allocator)
					args[0] = arg
					idx_expr := new(hir.Index_Expr)
					idx_expr^ = {
						span       = node.span,
						collection = collection,
						args       = args,
						type       = type.value,
					}
					return idx_expr
				}
			}

			diagnostics.emit(
				.Invalid_Index_Of,
				ast.span(node.collection),
				"map indexing only allows a single key",
				collection_type,
			)
			return nil

		case ^hir.Tagged_Type:
			return _select_index(ts, collection, type.base, node, scope)
		case ^hir.Distinct_Type:
			return _select_index(ts, collection, type.underlying, node, scope)

		case hir.Fixed_Decimal:
		case ^hir.Struct_Type:
		case ^hir.Enum_Type:
		case ^hir.Interface:
		case ^hir.Generic_Type:
		case ^hir.Optional_Type:
		case ^hir.Pointer_Type:
		case ^hir.Func_Type:
		}

		diagnostics.emit(
			.Invalid_Index_Of,
			ast.span(node.collection),
			"indexing not allowed on expressions of type %s",
			collection_type,
		)

		return nil
	}

	switch collection in evaluate(ts, node.collection, scope) {
	case Comptime_Value:
		panic("TODO: comptime evaluation of index expressions")

	case hir.Expression:
		type, unit, type_ok := hir.type_and_unit(collection)
		if !type_ok {
			if _, is_poison := collection.(^hir.Poison); !is_poison {
				diagnostics.emit(
					.Invalid_Index_Of,
					hir.span(collection),
					"indexing is not possible on expressions which do not return values",
				)
			}
			return hir.Expression(poison(ts, node.span))
		}

		if ind := _select_index(ts, collection, type, node, scope); ind != nil {
			ind.unit = unit
			return hir.Expression(ind)
		}

	case ^resolver.Import:
		diagnostics.emit(.Invalid_Index_Of, ast.span(node.collection), "you cannot index imports")

	case ^resolver.Builtin:
		diagnostics.emit(
			.Invalid_Index_Of,
			ast.span(node.collection),
			"you cannot index builtin '%s'",
			collection.name,
		)
	case Placeholder:
		diagnostics.emit(.Invalid_Index_Of, ast.span(node.collection), "you cannot index _")
	}

	return hir.Expression(poison(ts, node.span))
}

_eval_callish_expr :: proc(
	ts: ^Translation_State,
	callish: ^ast.Callish_Expr,
	scope: resolver.Scope,
) -> Eval_Result {
	evaluated_callee := evaluate(ts, callish.callee, scope)

	switch callee in evaluated_callee {
	case nil:
		panic("callee evaluated to nil")
	case Comptime_Value:
		diagnostics.emit(.Not_Callable, ast.span(callish.callee), "cannot call a %s", callee.type)
	case hir.Expression:
		if c, is_poison := callee.(^hir.Poison); is_poison {
			c.span = callish.span
			return hir.Expression(c)
		}
		return _eval_normal_call(ts, callish, callee, scope)
	case Placeholder:
		diagnostics.emit(.Not_Callable, ast.span(callish.callee), "_ is not callable")
		return hir.Expression(poison(ts, callish.span))
	case ^resolver.Import:
		diagnostics.emit(.Not_Callable, ast.span(callish.callee), "imports are not callable")
		return hir.Expression(poison(ts, callish.span))
	case ^resolver.Builtin:
		#partial switch callee.kind {
		case .Callable:
			return _eval_intrinsic_call(ts, callish, callee, scope)
		case .Parametric_Type:
			type, ok := _build_parametric_builtin_type(ts, callee, callish, scope)
			if ok {
				return hir.Expression(type)
			} else {
				return hir.Expression(poison(ts, callish.span))
			}
		case:
			diagnostics.emit(
				.Not_Callable,
				ast.span(callish.callee),
				"builtin '%s' is not callable",
				callee.name,
			)
		}
	}

	return hir.Expression(poison(ts, callish.span))
}

_eval_normal_call :: proc(
	ts: ^Translation_State,
	callish: ^ast.Callish_Expr,
	callee: hir.Expression,
	scope: resolver.Scope,
) -> hir.Expression {
	type, _, ok := hir.type_and_unit(callee)

	if !ok {
		diagnostics.emit(
			.Expected_Single_Value,
			ast.span(callish.callee),
			"cannot call an expression that does not return a value",
		)
		return poison(ts, callish.span)
	}

	arg_exprs, args_ok := _arg_list(ts, callish.args, scope)
	if !args_ok {
		return poison(
			ts,
			common.merge_spans(callish.args[0].span, callish.args[len(callish.args) - 1].span) if len(callish.args) > 0 else callish.span,
		)
	}

	#partial switch type in type {
	case ^hir.Func_Type:
		return _build_func_call(ts, callish.span, callee, type, arg_exprs)
	case hir.Primitive_Type:
		if comptime_known_type, ok := callee.(hir.Type); ok && type == .TypeID {
			if len(arg_exprs) != 1 {
				diagnostics.emit(
					.Call_Arity_Mismatch,
					callish.span,
					"call-style casts can only take one argument (this one got %d)",
					len(arg_exprs),
				)
				return poison(ts, callish.span)
			}
			if arg_exprs[0].name != nil {
				diagnostics.emit(
					.Named_Cast_Argument,
					arg_exprs[0].span,
					"call-style cast argument cannot be passed by name",
				)
				return poison(ts, callish.span)
			}

			return _eval_cast(
				ts,
				comptime_known_type,
				arg_exprs[0].value,
				callish.span,
				arg_exprs[0].span,
			)
		}
	}

	diagnostics.emit(.Not_Callable, ast.span(callish.callee), "cannot call a %s", type)
	return poison(ts, callish.span)
}

_type_and_unit :: proc(er: Eval_Result) -> (Comptime_Type, hir.Realized_Unit, bool) {
	switch er in er {
	case Comptime_Value:
		return er.type, er.unit, true
	case hir.Expression:
		return hir.type_and_unit(er)
	case ^resolver.Import, ^resolver.Builtin, Placeholder:
	}

	return nil, nil, false
}

_primitive_zero :: proc(type: Comptime_Type) -> common.Primitive_Value {
	switch type in type {
	case Flexible_Type:
		switch type.affinity {
		case .Integer, .Unsigned_Integer, .Decimal, .Binary_Float, .Rational:
			return exact.RAT_ZERO
		case .Boolean:
			return false
		case .String:
			return ""
		case .Rune:
			return rune(0)
		case .Byte:
			return u8(0)
		case .Nil:
			return Untyped_Nil{}
		case .Any_Zero:
			return Untyped_Zero{}
		}
	case hir.Type:
		#partial switch concrete in type {
		case hir.Fixed_Decimal:
			return exact.RAT_ZERO
		case hir.Primitive_Type:
			switch concrete {
			case .Int,
			     .Int128,
			     .Int64,
			     .Int32,
			     .Int16,
			     .Int8,
			     .UInt128,
			     .UInt64,
			     .UInt32,
			     .UInt16,
			     .UInt8,
			     .Real64,
			     .Real32,
			     .Real16,
			     .AnyDecimal:
				return exact.RAT_ZERO
			case .Rune:
				return rune(0)
			case .Byte:
				return byte(0)
			case .Boolean:
				return false
			case .String:
				return ""
			case .Any, .RawPtr:
				return Untyped_Nil{}
			case .TypeID:
				panic("_primitive_zero(...) should only be called with zeroable types")
			}
		case ^hir.Pointer_Type, ^hir.Optional_Type:
			return Untyped_Nil{}
		case:
			panic("_primitive_zero(...) should only be called with zeroable types")
		}
	}
	panic("_primitive_zero(...) should only be called with zeroable types")
}


is_static_zero :: proc(expr: hir.Expression) -> bool {
	type, _, ok := hir.type_and_unit(expr)
	if !ok || !is_zeroable(type) {
		return false
	}

	#partial switch e in expr {
	case ^hir.Const_Expr:
		switch value in e.value {
		case i8:
			return value == 0
		case u8:
			return value == 0
		case i16:
			return value == 0
		case u16:
			return value == 0
		case i32:
			return value == 0
		case u32:
			return value == 0
		case i64:
			return value == 0
		case u64:
			return value == 0
		case i128:
			return value == 0
		case u128:
			return value == 0
		case exact.Decimal:
			return exact.is_one(value.significand)
		case f16:
			return value == 0.0
		case f32:
			return value == 0.0
		case f64:
			return value == 0.0
		case string:
			return value == ""
		case bool:
			return !value
		case hir.Nil_Of, hir.Zero_Of:
			return true
		}
	case ^hir.Cast_Expr:
		return is_static_zero(e.expr)
	case ^hir.Unit_Conversion_Expr:
		return is_static_zero(e.expr)
	case ^hir.Unit_Reinterpret_Expr:
		return is_static_zero(e.expr)
	}

	return false
}
