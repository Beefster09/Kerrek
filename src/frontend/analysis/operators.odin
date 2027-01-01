package analysis


import "base:runtime"
import "core:fmt"
import "core:math"
import "core:math/big"
import "core:reflect"
import "core:strings"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"

MAX_POWER_EXPONENT :: 24

Operator_Compat_Category :: enum {
	Empty,
	Integer,
	Rational,
	Bin_Float,
	Boolean,
	Ordered,
	Opaque,
	Enum,
}

Operator_Compat_Data :: struct {
	name:              string,
	supported_binops:  bit_set[common.Binary_Op],
	supported_unops:   bit_set[common.Unary_Op],
	binop_diagnostics: proc(_: ^diagnostics.Diagnostic, _: common.Binary_Op),
	unop_diagnostics:  proc(_: ^diagnostics.Diagnostic, _: common.Unary_Op),
}

@(rodata)
OP_CATEGORY_DEFS := [Operator_Compat_Category]Operator_Compat_Data {
	.Integer = {
		name = "integer",
		supported_binops = {
			.Add,
			.Subtract,
			.Multiply,
			.Truncate_Divide,
			.Power,
			.Modulo,
			.Remainder,
			.Equal,
			.Not_Equal,
			.Less,
			.Less_Equal,
			.Greater,
			.Greater_Equal,
		},
		supported_unops = {.Positive, .Negate},
		binop_diagnostics = proc(diag: ^diagnostics.Diagnostic, op: common.Binary_Op) {
			#partial switch op {
			case .True_Divide:
				diagnostics.suggest(
					diag,
					"did you mean to use // ? (the truncated division operator)",
				)
			}
		},
	},
	.Rational = {
		name = "rational",
		supported_binops = {
			.Add,
			.Subtract,
			.Multiply,
			.True_Divide,
			.Truncate_Divide,
			.Power,
			.Modulo,
			.Remainder,
			.Equal,
			.Not_Equal,
			.Less,
			.Less_Equal,
			.Greater,
			.Greater_Equal,
		},
		supported_unops = {.Positive, .Negate},
	},
	.Bin_Float = {
		name = "binary floating point",
		supported_binops = {
			.Add,
			.Subtract,
			.Multiply,
			.True_Divide,
			.Truncate_Divide,
			.Power,
			.Modulo,
			.Remainder,
			.Less,
			.Less_Equal,
			.Greater,
			.Greater_Equal,
		},
		supported_unops = {.Positive, .Negate},
		binop_diagnostics = proc(diag: ^diagnostics.Diagnostic, op: common.Binary_Op) {
			#partial switch op {
			case .Equal, .Not_Equal:
				diagnostics.suggest(
					diag,
					"consider using an approximate equality function from intrinsics:float",
				)
			}
		},
	},
	.Ordered = {
		name = "ordered",
		supported_binops = {.Equal, .Not_Equal, .Less, .Less_Equal, .Greater, .Greater_Equal},
	},
	.Boolean = {
		name = "boolean",
		supported_binops = {.Equal, .Not_Equal, .And, .Or},
		supported_unops = {.Not},
	},
	.Enum = {name = "enum", supported_binops = {.Is, .Is_Not}},
	.Opaque = {name = "opaque", supported_binops = {.Equal, .Not_Equal}},
	.Empty = {name = "no-operator", supported_binops = {}},
}

_op_category_of :: proc(typ: Comptime_Type) -> Operator_Compat_Category {
	switch comptime_type in typ {
	case Flexible_Type:
		switch comptime_type.affinity {
		case .Boolean:
			return .Boolean
		case .String, .Rune, .Byte:
			return .Ordered
		case .Integer, .Unsigned_Integer:
			return .Integer
		case .Decimal, .Rational:
			return .Rational
		case .Binary_Float:
			return .Bin_Float
		case .Nil, .Any_Zero:
			return .Opaque // maybe needs to be "unknown"?
		}

	case hir.Type:
		switch concrete in comptime_type {
		case ^hir.Distinct_Type:
			return _op_category_of(concrete.underlying)
		case ^hir.Tagged_Type:
			return _op_category_of(concrete.base)
		case ^hir.Enum_Type:
			return .Enum // FIXME: some enums support == and != as well
		case ^hir.Struct_Type:
			return .Empty // FIXME: this should depend on the category of each of its members
		case ^hir.Fixed_Array_Type:
			return _op_category_of(concrete.elem)
		case hir.Fixed_Decimal:
			return .Rational
		case hir.Primitive_Type:
			switch concrete {
			case .Boolean:
				return .Boolean
			case .String, .Rune, .Byte:
				return .Ordered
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
			     .UInt8:
				return .Integer
			case .Real64, .Real32, .Real16:
				return .Bin_Float
			case .TypeID, .AnyDecimal, .RawPtr:
				return .Opaque
			case .Any:
				return .Empty
			}
		case ^hir.Interface,
		     ^hir.Generic_Type,
		     ^hir.Dynamic_Array_Type,
		     ^hir.View_Type,
		     ^hir.Map_Type,
		     ^hir.Optional_Type,
		     ^hir.Pointer_Type,
		     ^hir.Func_Type:
			return .Opaque
		}
	}
	return .Opaque
}

_eval_unary :: proc(
	ts: ^Translation_State,
	unary: ^ast.Unary_Expr,
	scope: resolver.Scope,
	type_hint: hir.Type = nil,
) -> Eval_Result {
	expr := evaluate(ts, unary.expr, scope)

	assert(expr != nil)
	if poison, is_poison := util.chain_extract(expr, hir.Expression, ^hir.Poison); is_poison {
		poison.span = unary.span
		return hir.Expression(poison)
	}

	type, unit, has_value := _type_and_unit(expr)

	if !has_value {
		diagnostics.emit(
			.Expected_Single_Value,
			ast.span(unary.expr),
			"this expression does not return a value",
		)
		return hir.Expression(poison(ts, unary.span))
	}

	op_compat := OP_CATEGORY_DEFS[_op_category_of(type)]
	if unary.op not_in op_compat.supported_unops {
		diag := diagnostics.emit(
			.Unop_Not_Defined,
			unary.span,
			"operator %s is not supported for type %s",
			common.UNARY_OP_STRINGS[unary.op],
			type,
		)
		if op_compat.unop_diagnostics != nil {
			op_compat.unop_diagnostics(diag, unary.op)
		}
		return hir.Expression(poison(ts, unary.span))
	}

	switch expr in expr {
	case Comptime_Value:
		return Comptime_Value {
			value = _comptime_unop(unary.op, expr.value, ts.output.allocator, type),
			type = type,
			unit = unit,
		}
	case hir.Expression:
		inferred_type, inferred := infer_type(type, unary.span)
		if !inferred {
			return hir.Expression(poison(ts, unary.span))
		}
		result := new(hir.Unary_Expr, ts.output.allocator)
		result^ = {
			span = unary.span,
			op   = unary.op,
			expr = expr,
			type = inferred_type,
			unit = unit,
		}
		return hir.Expression(result)
	case Placeholder:
		diagnostics.emit(
			.Symbol_Not_Operand,
			unary.span,
			"_ is not a valid operand of unary %s",
			common.UNARY_OP_STRINGS[unary.op],
		)
		return hir.Expression(poison(ts, unary.span))
	case ^resolver.Import:
		diagnostics.emit(
			.Symbol_Not_Operand,
			unary.span,
			"this is an import, which is not a valid operand of unary %s",
			common.UNARY_OP_STRINGS[unary.op],
		)
		return hir.Expression(poison(ts, unary.span))
	case ^resolver.Builtin:
		diagnostics.emit(
			.Symbol_Not_Operand,
			unary.span,
			"this is a builtin, which is not a valid operand of unary %s",
			common.UNARY_OP_STRINGS[unary.op],
		)
		return hir.Expression(poison(ts, unary.span))
	}

	unreachable()
}

_eval_binop :: proc(
	ts: ^Translation_State,
	binop: ^ast.Binop_Expr,
	scope: resolver.Scope,
	type_hint: hir.Type = nil,
) -> Eval_Result {
	lhs := evaluate(ts, binop.lhs, scope)
	rhs := evaluate(ts, binop.rhs, scope)
	assert(lhs != nil && rhs != nil)
	if poison, is_poison := util.chain_extract(lhs, hir.Expression, ^hir.Poison); is_poison {
		poison.span = binop.span
		return hir.Expression(poison)
	}
	if poison, is_poison := util.chain_extract(rhs, hir.Expression, ^hir.Poison); is_poison {
		poison.span = binop.span
		return hir.Expression(poison)
	}

	ltype, lunit, lok := _type_and_unit(lhs)
	rtype, runit, rok := _type_and_unit(rhs)

	if !lok {
		diagnostics.emit(
			.Expected_Single_Value,
			ast.expression_span(binop.lhs),
			"this expression does not return a value",
		)
	}

	if !rok {
		diagnostics.emit(
			.Expected_Single_Value,
			ast.expression_span(binop.rhs),
			"this expression does not return a value",
		)
	}

	if !lok || !rok {
		return hir.Expression(poison(ts, binop.span))
	}

	if binop.op == .Power {
		return _eval_static_power(ts, lhs, rhs, binop)
	}

	if binop.op == .Multiply && is_boolean(ltype) {
		return _eval_boolean_multiply(ts, lhs, rhs, rtype, binop.span, ast.span(binop.rhs))
	}

	if binop.op == .Multiply && is_boolean(rtype) {
		return _eval_boolean_multiply(ts, rhs, lhs, ltype, binop.span, ast.span(binop.lhs))
	}

	calculation_hint := type_hint
	if calculation_hint != nil &&
	   binop.op not_in OP_CATEGORY_DEFS[_op_category_of(calculation_hint)].supported_binops {
		calculation_hint = nil
	}

	if dec_result, dec_ok := _try_decimal_binop(ts, binop, lhs, rhs, type_hint); dec_ok {
		return dec_result
	}

	coerced_type, coerce_ok := coerce(
		ltype,
		rtype,
		calculation_hint if binop.op in common.ARITHMETIC_BINOPS else nil,
	)
	if !coerce_ok {
		diagnostics.emit(
			.Binop_Not_Defined,
			binop.span,
			"operator %s is not supported for types %s and %s" +
			" and no implicit conversion between them exists",
			common.BINARY_OP_STRINGS[binop.op],
			ltype,
			rtype,
		)
		return hir.Expression(poison(ts, binop.span))
	}

	// constant string concatenation
	if binop.op == .Add {
		if l, r, ok := util.extract_pair(lhs, rhs, Comptime_Value); ok {
			if lstr, rstr, str_ok := util.extract_pair(l.value, r.value, string); str_ok {
				return Comptime_Value {
					value = strings.concatenate({lstr, rstr}, ts.allocator),
					type = coerced_type,
					unit = hir.Indeterminate_Unit.No_Unit,
				}
			}
		}
	}

	op_compat := OP_CATEGORY_DEFS[_op_category_of(coerced_type)]
	if binop.op not_in op_compat.supported_binops {
		diag := diagnostics.emit(
			.Binop_Not_Defined,
			binop.span,
			"operator %s is not supported for type %s",
			common.BINARY_OP_STRINGS[binop.op],
			coerced_type,
		)
		if op_compat.binop_diagnostics != nil {
			op_compat.binop_diagnostics(diag, binop.op)
		}
		return hir.Expression(poison(ts, binop.span))
	}

	res_unit, u_lhs, u_rhs, unit_ok := _eval_binop_unit(
		ts,
		binop.op,
		{ast.span(binop.lhs), lhs, ltype, lunit},
		{ast.span(binop.rhs), rhs, rtype, runit},
		binop.span,
	)
	if !unit_ok {
		return hir.Expression(poison(ts, binop.span))
	}

	return _finish_eval_binop(
		ts,
		binop.op,
		type = coerced_type,
		unit = res_unit,
		lhs = u_lhs,
		rhs = u_rhs,
		full_span = binop.span,
		left_span = ast.span(binop.lhs),
		right_span = ast.span(binop.rhs),
	)
}

_finish_eval_binop :: proc(
	ts: ^Translation_State,
	op: common.Binary_Op,
	type: Comptime_Type,
	unit: hir.Realized_Unit,
	lhs, rhs: Eval_Result,
	full_span, left_span, right_span: common.Span,
) -> Eval_Result {
	if l, r, ok := util.extract_pair(lhs, rhs, Comptime_Value); ok {
		result_type := type
		result_unit := unit
		if op in common.COMPARISON_BINOPS {
			result_type = resolver.Flexible_Type {
				affinity = .Boolean,
			}
			result_unit = hir.Indeterminate_Unit.No_Unit
		} else if _, _, both_flex := util.extract_pair(l.type, r.type, resolver.Flexible_Type);
		   both_flex {
			if op == .True_Divide {
				result_type = resolver.Flexible_Type {
					affinity = .Rational,
				}
			} else if op == .Truncate_Divide {
				result_type = resolver.Flexible_Type {
					affinity = .Integer,
				}
			}
		}

		result := _comptime_binop(op, l.value, r.value, ts.output.allocator, result_type)

		// TODO: extend/replace this with proper range checking for ALL concrete types
		// though perhaps it is fine that it isn't checked until materialization
		if res_number, ok := result.(exact.Rat);
		   ok && exact.is_negative(res_number) && !is_signed(result_type) {
			if res_flex, is_flex := result_type.(Flexible_Type);
			   is_flex && res_flex.affinity == .Unsigned_Integer {
				result_type = Flexible_Type {
					affinity = .Integer,
				}
			} else {
				diagnostics.emit(
					.TBD,
					full_span,
					"the type of this expression is %s, but its value is negative",
					result_type,
				)
			}
		}

		return Comptime_Value{value = result, type = result_type, unit = result_unit}
	}

	real_lhs, l_ok := materialize_expression(ts, lhs, left_span, type)
	real_rhs, r_ok := materialize_expression(ts, rhs, right_span, type)

	if !l_ok || !r_ok {
		return hir.Expression(poison(ts, full_span))
	}

	real_lhs_type, real_lhs_unit, l_ok2 := hir.type_and_unit(real_lhs)
	real_rhs_type, real_rhs_unit, r_ok2 := hir.type_and_unit(real_rhs)
	assert(l_ok2 && r_ok2)

	inferred_type, inferred := infer_type(type, full_span)
	if !inferred {
		return hir.Expression(poison(ts, full_span))
	}

	if !types_equal(real_lhs_type, inferred_type) {
		cast_expr := new(hir.Cast_Expr, ts.output.allocator)
		cast_expr^ = {
			span = left_span,
			type = inferred_type,
			to   = inferred_type,
			unit = real_lhs_unit,
			expr = real_lhs,
		}
		real_lhs = cast_expr
	}

	if !types_equal(real_rhs_type, inferred_type) {
		cast_expr := new(hir.Cast_Expr, ts.output.allocator)
		cast_expr^ = {
			span = right_span,
			type = inferred_type,
			to   = inferred_type,
			unit = real_rhs_unit,
			expr = real_rhs,
		}
		real_rhs = cast_expr
	}

	result := new(hir.Binop_Expr, ts.output.allocator)
	result^ = {
		span = full_span,
		op   = op,
		lhs  = real_lhs,
		rhs  = real_rhs,
		type = inferred_type if op not_in common.COMPARISON_BINOPS else .Boolean,
		unit = unit,
	}
	return hir.Expression(result)
}

_eval_boolean_multiply :: proc(
	ts: ^Translation_State,
	boolval: Eval_Result,
	nonbool: Eval_Result,
	nonbool_type: Comptime_Type,
	whole_span, nonbool_span: common.Span,
) -> Eval_Result {
	if !is_zeroable(nonbool_type) {
		diagnostics.emit(
			.Nonzeroable_Operand,
			whole_span,
			"cannot multiply Boolean and %v because %v does not have a well-defined zero value",
			nonbool_type,
			nonbool_type,
		)
		return nil
	}

	switch boolean in boolval {
	case Comptime_Value:
		value := boolean.value.(bool)
		if value {
			return nonbool
		} else {
			_, unit, has_value := _type_and_unit(nonbool)
			assert(has_value)
			return Comptime_Value {
				value = _primitive_zero(nonbool_type),
				type = nonbool_type,
				unit = unit,
			}
		}

	case hir.Expression:
		if known, ok := nonbool.(Comptime_Value); ok {
			if_true, mat_ok := materialize_value(ts, known, nonbool_span)
			if !mat_ok {
				return nil
			}
			typ, unit, has_value := hir.type_and_unit(if_true)
			assert(has_value)
			if_false := new(hir.Const_Expr, ts.output.allocator)
			if_false^ = {
				span = nonbool_span,
				value = hir.Zero_Of{type = typ},
				type = typ,
				unit = unit,
			}
			result := new(hir.Condition_Expr, ts.output.allocator)
			result^ = {
				span      = whole_span,
				condition = boolean,
				if_true   = if_true,
				if_false  = if_false,
				type      = typ,
				unit      = unit,
			}
			return hir.Expression(result)

		} else {
			nonbool_expr := nonbool.(hir.Expression)
			typ, unit, has_value := hir.type_and_unit(nonbool_expr)
			assert(has_value)
			if_false := new(hir.Const_Expr, ts.output.allocator)
			if_false^ = {
				span = nonbool_span,
				value = hir.Zero_Of{type = typ},
				type = typ,
				unit = unit,
			}
			result := new(hir.Condition_Expr, ts.output.allocator)
			result^ = {
				span      = whole_span,
				condition = boolean,
				if_true   = nonbool_expr,
				if_false  = if_false,
				type      = typ,
				unit      = unit,
			}
			return hir.Expression(result)
		}
	case Placeholder:
		diagnostics.emit(
			.Symbol_Not_Operand,
			nonbool_span,
			"_ cannot participate in boolean multiplication",
		)
		return hir.Expression(poison(ts, whole_span))
	case ^resolver.Import:
		diagnostics.emit(
			.Symbol_Not_Operand,
			nonbool_span,
			"imports cannot participate in boolean multiplication",
		)
		return hir.Expression(poison(ts, whole_span))
	case ^resolver.Builtin:
		diagnostics.emit(
			.Symbol_Not_Operand,
			nonbool_span,
			"builtins cannot participate in boolean multiplication",
		)
		return hir.Expression(poison(ts, whole_span))
	}

	unreachable()
}

_eval_static_power :: proc(
	ts: ^Translation_State,
	base: Eval_Result,
	exp: Eval_Result,
	binop: ^ast.Binop_Expr,
) -> Eval_Result {
	// these were already checked so assume it's valid and discard the ok args
	ltype, lunit, _ := _type_and_unit(base)
	rtype, runit, _ := _type_and_unit(exp)

	res_unit, u_lhs, u_rhs, unit_ok := _eval_binop_unit(
		ts,
		binop.op,
		{ast.expression_span(binop.lhs), base, ltype, lunit},
		{ast.expression_span(binop.rhs), exp, rtype, runit},
		binop.span,
	)
	if !unit_ok {
		return hir.Expression(poison(ts, binop.span))
	}

	b, base_is_comptime := base.(Comptime_Value)
	e, exp_is_comptime := exp.(Comptime_Value)
	if base_is_comptime && exp_is_comptime {
		return Comptime_Value {
			value = _comptime_binop(.Power, b.value, e.value, ts.output.allocator),
			type = ltype,
			unit = lunit,
		}
	}

	if !exp_is_comptime {
		diagnostics.emit(
			.Binop_Not_Defined,
			ast.span(binop.rhs),
			"power operator requires an integer exponent known at compile-time",
		)
		return hir.Expression(poison(ts, binop.span))
	}

	exp_value, exp_ok := e.value.(exact.Rat)
	if !exp_ok || !exact.is_one(exp_value.denominator) {
		diagnostics.emit(
			.Binop_Not_Defined,
			ast.span(binop.rhs),
			"power operator requires an integer exponent",
		)
		return hir.Expression(poison(ts, binop.span))
	}

	exp_u8, exp_in_u8_range := exact.to_int(exp_value, u8)
	exp_int := int(exp_u8)
	if !exp_in_u8_range || exp_int > MAX_POWER_EXPONENT {
		diagnostics.emit(
			.Binop_Not_Defined,
			ast.span(binop.rhs),
			"power operator only supports integer exponents from 0 to %d",
			MAX_POWER_EXPONENT,
		)
		return hir.Expression(poison(ts, binop.span))
	}

	result := new(hir.Power_Expr, ts.output.allocator)
	result^ = {
		span     = binop.span,
		base     = base.(hir.Expression),
		exponent = exp_int,
		type     = ltype.(hir.Type), // FIXME: this is wrong for decimals
		unit     = res_unit,
	}
	return hir.Expression(result)
}

_try_decimal_binop :: proc(
	ts: ^Translation_State,
	binop: ^ast.Binop_Expr,
	lhs, rhs: Eval_Result,
	type_hint: hir.Type,
) -> (
	Eval_Result,
	bool,
) {
	if binop.op == .Power || binop.op not_in OP_CATEGORY_DEFS[.Rational].supported_binops {
		return nil, false
	}

	// these were already checked so assume it's valid and discard the ok args
	ltype, lunit, _ := _type_and_unit(lhs)
	rtype, runit, _ := _type_and_unit(rhs)

	_get_dec_type :: proc(ct: Comptime_Type) -> (hir.Fixed_Decimal, bool) {
		// NOTE: this doesn't handle distinct types
		// distinct Decimals would need to be distinct over the entire Decimal family
		// but it's unclear if that's really a valuable use case of distinct
		// when units can cover most of the semantic distinction
		switch type in ct {
		case Flexible_Type:
			if type.affinity != .Decimal {
				return {}, false
			}
			ldec := hir.Fixed_Decimal {
				digits    = u8(type.digits),
				scale     = i8(type.scale),
				flags     = {.Inferred},
				magnitude = f32(type.digits),
			}
			return ldec, true
		case hir.Type:
			return type.(hir.Fixed_Decimal)
		}

		return {}, false
	}

	ldec, left_is_decimal := _get_dec_type(ltype)
	rdec, right_is_decimal := _get_dec_type(rtype)

	if !(left_is_decimal && right_is_decimal) {
		return nil, false
	}

	result_scale := 0
	result_digits := 0
	result_magnitude: f64
	#partial switch binop.op {
	case .Add, .Subtract:
		result_scale = max(int(ldec.scale), int(rdec.scale))
		result_digits =
			max(
				int(ldec.digits) + result_scale - int(ldec.scale),
				int(rdec.digits) + result_scale - int(rdec.scale),
			) +
			1
		lmagnitude := f64(ldec.magnitude) + f64(result_scale - int(ldec.scale))
		rmagnitude := f64(rdec.magnitude) + f64(result_scale - int(rdec.scale))
		larger := max(lmagnitude, rmagnitude)
		smaller := min(lmagnitude, rmagnitude)
		result_magnitude = larger + math.log10(1 + math.pow10(smaller - larger))
		result_magnitude = math.nextafter(result_magnitude, math.INF_F64)

	case .Multiply:
		result_scale = int(ldec.scale) + int(rdec.scale)
		result_digits = int(ldec.digits) + int(rdec.digits)
		result_magnitude = f64(ldec.magnitude) + f64(rdec.magnitude)

	case .True_Divide:
		hint_decimal, hint_ok := underlying_type(type_hint).(hir.Fixed_Decimal)
		if !hint_ok {
			diag := diagnostics.emit(
				.Decimal_Result_Scale_Required,
				binop.span,
				"decimal division requires a decimal result context with a defined scale",
			)
			return hir.Expression(poison(ts, binop.span)), true
		}
		result_scale = int(hint_decimal.scale)
		quotient_magnitude :=
			f64(ldec.magnitude) - f64(ldec.scale) + f64(rdec.scale) + f64(result_scale)
		result_magnitude = math.log10(math.pow10(quotient_magnitude) + 0.5)
		result_digits = max(1, int(math.ceil(result_magnitude)))
		result_magnitude = math.nextafter(result_magnitude, math.INF_F64)

		recommended_scale := int(max(rdec.scale, ldec.scale, 0))
		if result_scale < recommended_scale {
			diag := diagnostics.emit(
				.Dubious_Decimal_Scale,
				binop.span, // FIXME: make this point at the declared type instead of the expression
				"the decimal scale requested here is suspiciously coarse",
			)
			diagnostics.suggest(
				diag,
				"use at least Decimal(%d, %d)",
				recommended_scale + (result_digits - result_scale),
				recommended_scale,
			)
			diagnostics.reference(
				diag,
				ast.span(binop.lhs),
				"the lhs is a Decimal(%d, %d)",
				ldec.digits,
				ldec.scale,
			)
			diagnostics.reference(
				diag,
				ast.span(binop.rhs),
				"the rhs is a Decimal(%d, %d)",
				rdec.digits,
				rdec.scale,
			)
		}

	case .Truncate_Divide:
		result_scale = 0
		quotient_magnitude := f64(ldec.magnitude) - f64(ldec.scale) + f64(rdec.scale)
		result_magnitude = math.log10(math.ceil(math.pow10(quotient_magnitude)))
		result_digits = max(1, int(math.ceil(result_magnitude)))
		result_magnitude = math.nextafter(result_magnitude, math.INF_F64)

	case .Remainder, .Modulo:
		result_scale = max(int(ldec.scale), int(rdec.scale))
		result_digits = max(1, int(rdec.digits) + result_scale - int(rdec.scale))
		result_magnitude = f64(rdec.magnitude) + f64(result_scale - int(rdec.scale))

	case .Equal, .Not_Equal, .Less, .Less_Equal, .Greater, .Greater_Equal:
	case:
		return nil, false
	}


	result_decimal: hir.Fixed_Decimal
	if binop.op in common.ARITHMETIC_BINOPS {
		if result_scale < int(min(i8)) || result_scale > int(max(i8)) {
			diagnostics.emit(
				.Binop_Not_Defined,
				binop.span,
				"decimal result scale exceeds the compiler's representable range",
			)
			return hir.Expression(poison(ts, binop.span)), true
		}

		magnitude := f32(result_magnitude)
		if f64(magnitude) < result_magnitude {
			magnitude = math.nextafter(magnitude, math.inf_f32(1))
		}

		if binop.op == .True_Divide || binop.op == .Truncate_Divide {
			result_digits = max(1, int(math.ceil(magnitude)))
		}

		if magnitude >= common.INT128_DECIMAL_MAX_MAGNITUDE {
			diag := diagnostics.emit(
				.Binop_Not_Defined,
				binop.span,
				"this value can't be proven to fit within the 128-bit signed integer range",
			)
			diagnostics.note(
				diag,
				"the estimated number of bits required is %.2f",
				magnitude * math.log2_f32(10) + 1,
			)
			return hir.Expression(poison(ts, binop.span)), true
		}

		result_decimal = {
			digits    = u8(result_digits),
			scale     = i8(result_scale),
			flags     = {.Intermediate},
			magnitude = magnitude,
		}
	}

	result_unit, u_lhs, u_rhs, units_ok := _eval_binop_unit(
		ts,
		binop.op,
		{ast.expression_span(binop.lhs), lhs, ltype, lunit},
		{ast.expression_span(binop.rhs), rhs, rtype, runit},
		binop.span,
	)
	if !units_ok {
		return hir.Expression(poison(ts, binop.span)), true
	}

	if l, r, both_comptime := util.extract_pair(u_lhs, u_rhs, Comptime_Value); both_comptime {
		result_type: Comptime_Type
		#partial switch binop.op {
		case .True_Divide:
			result_type = Flexible_Type {
				affinity = .Rational,
			}
		case .Truncate_Divide:
			result_type = Flexible_Type {
				affinity = .Integer,
			}
		case .Equal, .Not_Equal, .Less, .Less_Equal, .Greater, .Greater_Equal:
			result_type = Flexible_Type {
				affinity = .Boolean,
			}
		case:
			result_type = Flexible_Type {
				affinity = .Decimal,
				digits   = i32(result_digits),
				scale    = i32(result_scale),
			}
		}
		result := Comptime_Value {
			value = _comptime_binop(binop.op, l.value, r.value, ts.output.allocator),
			type  = result_type,
			unit  = result_unit if binop.op in common.ARITHMETIC_BINOPS else hir.Indeterminate_Unit.No_Unit,
		}
		return result, true
	}

	_materialize_subexpr :: proc(
		ts: ^Translation_State,
		v: Eval_Result,
		dec_type: hir.Fixed_Decimal,
		span: common.Span,
	) -> (
		hir.Expression,
		bool,
	) {
		switch value in v {
		case Comptime_Value:
			return materialize_value(ts, value, span, dec_type)
		case hir.Expression:
			return value, true
		case ^resolver.Import, ^resolver.Builtin, Placeholder:
			return nil, false
		}
		unreachable()
	}

	l, l_materialized := _materialize_subexpr(ts, lhs, ldec, ast.span(binop.lhs))
	r, r_materialized := _materialize_subexpr(ts, rhs, rdec, ast.span(binop.rhs))
	if !(l_materialized && r_materialized) {
		return hir.Expression(poison(ts, binop.span)), true
	}

	result := new(hir.Binop_Expr, ts.output.allocator)
	result^ = {
		span = binop.span,
		op   = binop.op,
		lhs  = l,
		rhs  = r,
		type = result_decimal if binop.op in common.ARITHMETIC_BINOPS else hir.Primitive_Type.Boolean,
		unit = result_unit,
	}
	return hir.Expression(result), true
}

_comptime_unop :: proc(
	op: common.Unary_Op,
	value: common.Primitive_Value,
	allocator: runtime.Allocator,
	type: Comptime_Type = nil,
) -> common.Primitive_Value {
	switch op {
	case .Positive:
		return exact.clone(value.(exact.Rat), allocator)
	case .Negate:
		return exact.negate(value.(exact.Rat), allocator)
	case .Not:
		return !value.(bool)
	case .Bitwise_Complement:
		width, signed := _bitwise_shape(type)
		assert(width > 0, "comptime bitwise complement requires an integer of a known size")
		n := _integer_value(value.(exact.Rat))
		result := exact.int_sub(exact.Int(i128(-1)), n, allocator)
		return exact.Rat{_truncate_integer(result, width, signed, allocator), 1}
	}

	fmt.panicf(
		"missing implementation of %s %T",
		common.UNARY_OP_STRINGS[op],
		reflect.get_union_variant(value),
	)
}

_comptime_binop :: proc(
	op: common.Binary_Op,
	lhs, rhs: common.Primitive_Value,
	allocator: runtime.Allocator,
	type: Comptime_Type = nil,
) -> common.Primitive_Value {
	switch op {
	case .Add:
		return exact.add(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Subtract:
		return exact.sub(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Multiply:
		return exact.mul(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .True_Divide:
		return exact.div(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Truncate_Divide:
		return exact.truncdiv(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Remainder:
		return exact.rem(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Modulo:
		return exact.mod(lhs.(exact.Rat), rhs.(exact.Rat), allocator)
	case .Power:
		r := rhs.(exact.Rat)
		if exact.is_one(r.denominator) &&
		   r.numerator.(i128) >= -i128(max(int)) &&
		   r.numerator.(i128) <= i128(max(int)) {
			return exact.pow(lhs.(exact.Rat), int(r.numerator.(i128)), allocator)
		} else {
			fmt.panicf(
				"%T %s %T is only supported for integer exponents in 64-bit signed integer range",
				reflect.get_union_variant(lhs),
				common.BINARY_OP_STRINGS[op],
				reflect.get_union_variant(rhs),
			)
		}
	case .Equal:
		return _comptime_equal(lhs, rhs)
	case .Not_Equal:
		return !_comptime_equal(lhs, rhs)
	case .Less:
		return _comptime_less(lhs, rhs)
	case .Less_Equal:
		return !_comptime_less(rhs, lhs)
	case .Greater:
		return _comptime_less(rhs, lhs)
	case .Greater_Equal:
		return !_comptime_less(lhs, rhs)
	case .Is:
	case .Is_Not:
	case .And:
		return lhs.(bool) && rhs.(bool)
	case .Or:
		return lhs.(bool) || rhs.(bool)
	case .Bitwise_And:
		l := _integer_value(lhs.(exact.Rat))
		r := _integer_value(rhs.(exact.Rat))
		return exact.Rat{exact.int_bit_and(l, r, allocator), 1}
	case .Bitwise_Or:
		l := _integer_value(lhs.(exact.Rat))
		r := _integer_value(rhs.(exact.Rat))
		return exact.Rat{exact.int_bit_or(l, r, allocator), 1}
	case .Bitwise_Xor:
		l := _integer_value(lhs.(exact.Rat))
		r := _integer_value(rhs.(exact.Rat))
		return exact.Rat{exact.int_bit_xor(l, r, allocator), 1}
	case .Bitwise_Shift_Left, .Bitwise_Shift_Right, .Bitwise_Rotate_Left, .Bitwise_Rotate_Right:
		width, signed := _bitwise_shape(type)
		l := _integer_value(lhs.(exact.Rat))
		r := _integer_value(rhs.(exact.Rat))
		assert(!exact.int_is_negative(r), "bit count must be nonnegative")
		rotate := op == .Bitwise_Rotate_Left || op == .Bitwise_Rotate_Right
		assert(!rotate || width > 0, "rotation requires a fixed-width integer type")
		if width > 0 && exact.int_ge(r, exact.Int(i128(width))) {
			if rotate {
				r = exact.int_mod(r, exact.Int(i128(width)), context.temp_allocator)
			} else if op == .Bitwise_Shift_Right && exact.int_is_negative(l) {
				return exact.Rat{-1, 1}
			} else {
				return exact.RAT_ZERO
			}
		}
		if op == .Bitwise_Shift_Right &&
		   exact.int_ge(r, exact.Int(i128(exact.int_bit_length(l)))) {
			return exact.Rat{-1 if exact.int_is_negative(l) else 0, 1}
		}
		count, count_ok := exact.to_int(exact.Rat{r, 1}, int)
		assert(count_ok, "bit count exceeds the supported range")
		if rotate {
			l = _truncate_integer(l, width, false, context.temp_allocator)
		}
		result: exact.Int
		#partial switch op {
		case .Bitwise_Shift_Left:
			result = exact.int_shl(l, uint(count), allocator)
		case .Bitwise_Shift_Right:
			result = exact.int_shr(l, uint(count), allocator)
		case .Bitwise_Rotate_Left, .Bitwise_Rotate_Right:
			if count == 0 {
				result = exact.clone_int(l, allocator)
			} else {
				left := count if op == .Bitwise_Rotate_Left else width - count
				a := exact.int_shl(l, uint(left), context.temp_allocator)
				b := exact.int_shr(l, uint(width - left), context.temp_allocator)
				result = exact.int_bit_or(a, b, context.temp_allocator)
			}
		case:
			unreachable()
		}
		return exact.Rat{_truncate_integer(result, width, signed, allocator), 1}
	}

	fmt.panicf(
		"missing implementation of %T %s %T",
		reflect.get_union_variant(lhs),
		common.BINARY_OP_STRINGS[op],
		reflect.get_union_variant(rhs),
	)
}

_integer_value :: proc(value: exact.Rat) -> exact.Int {
	assert(exact.is_one(value.denominator), "bitwise operands must be integers")
	return value.numerator
}

_bitwise_shape :: proc(type: Comptime_Type) -> (width: int, signed: bool) {
	if type == nil {
		return
	}
	switch t in underlying_type(type) {
	case hir.Type:
		if primitive, ok := t.(hir.Primitive_Type); ok {
			meta := PRIMITIVE_TYPE_METADATA[primitive]
			if meta.numeric_class == .Integer && meta.size_bytes > 0 {
				return meta.size_bytes * 8, meta.signedness == .Signed
			}
		}
	case resolver.Flexible_Type:
	}
	return
}

_truncate_integer :: proc(
	value: exact.Int,
	width: int,
	signed: bool,
	allocator: runtime.Allocator,
) -> exact.Int {
	if width == 0 {
		return exact.clone_int(value, allocator)
	}
	modulus := exact.int_shl(1, uint(width), context.temp_allocator)
	mask := exact.int_sub(modulus, 1, context.temp_allocator)
	result := exact.int_bit_and(value, mask, context.temp_allocator)
	if signed && exact.int_ge(result, exact.int_shl(1, uint(width - 1), context.temp_allocator)) {
		return exact.int_sub(result, modulus, allocator)
	}
	return exact.clone_int(result, allocator)
}

_comptime_equal :: proc(lhs, rhs: common.Primitive_Value) -> bool {
	switch l in lhs {
	case exact.Rat:
		return exact.eq(l, rhs.(exact.Rat))
	case string:
		return l == rhs.(string)
	case rune:
		return l == rhs.(rune)
	case byte:
		return l == rhs.(byte)
	case bool:
		return l == rhs.(bool)
	case Untyped_Nil, Untyped_Zero:
		panic("untyped values should have already been coerced")
	}
	return false
}

_comptime_less :: proc(lhs, rhs: common.Primitive_Value) -> bool {
	switch l in lhs {
	case exact.Rat:
		return exact.lt(l, rhs.(exact.Rat))
	case string:
		return strings.compare(l, rhs.(string)) < 0
	case rune:
		return l < rhs.(rune)
	case byte:
		return l < rhs.(byte)
	case bool, Untyped_Nil, Untyped_Zero:
		panic("value does not support ordering")
	}
	return false
}
