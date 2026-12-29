package analysis

import "base:intrinsics"
import "base:runtime"
import "core:strings"

import "../../common"
import "../../common/exact"
import "../../util"
import "../diagnostics"
import "../hir"
import "../resolver"


materialize_value :: proc(
	ts: ^Translation_State,
	value: Comptime_Value,
	span: common.Span,
	target: hir.Type = nil,
	loc := #caller_location,
) -> (
	hir.Expression,
	bool,
) {
	_fail :: proc(
		ts: ^Translation_State,
		value: any,
		real_type: hir.Type,
		span: common.Span,
	) -> (
		hir.Expression,
		bool,
	) {
		diag := diagnostics.emit(
			.Cannot_Materialize_Value,
			span,
			"%v cannot be represented as %s",
			value,
			real_type,
		)
		return poison(ts, span), false
	}

	real_type := target
	if real_type == nil {
		ok: bool
		real_type, ok = infer_type(value.type, span)
		if !ok {
			// infer_type already emitted the diagnostic
			return poison(ts, span), false
		}
	}

	if real_type == nil {
		diagnostics.emit(
			.Cannot_Materialize_Value,
			span,
			"the type of this value cannot be determined",
			real_type,
		)
		return poison(ts, span), false
	}
	if !_type_implicitly_converts(real_type, value.type) {
		diagnostics.emit(
			.Cannot_Materialize_Value,
			span,
			"cannot implicitly convert %s to %s",
			value.type,
			real_type,
		)
		return poison(ts, span), false
	}

	real_value: hir.Value
	switch v in value.value {

	case Untyped_Nil:
		if !is_nilable(real_type) {
			diagnostics.emit(
				.Cannot_Materialize_Value,
				span,
				"%s is not a nilable type",
				real_type,
			)
			return poison(ts, span), false
		}
		real_value = hir.Nil_Of {
			type = real_type,
		}

	case Untyped_Zero:
		if !is_zeroable(real_type) {
			diagnostics.emit(
				.Cannot_Materialize_Value,
				span,
				"%s is not a zeroable type",
				real_type,
			)
			return poison(ts, span), false
		}
		real_value = hir.Zero_Of {
			type = real_type,
		}

	case exact.Rat:
		ok := false
		#partial switch t in underlying_type(real_type) {
		case hir.Primitive_Type:
			real_value, ok = _materialize_primitive_number(t, v)
		case hir.Fixed_Decimal:
			if flex, flex_ok := value.type.(resolver.Flexible_Type); flex_ok {
				real_value, ok = _materialize_decimal(t, v, flex)
			}
		}

		if !ok {
			return _fail(ts, v, real_type, span)
		}

	case string:
		real_value = strings.clone(v, ts.output.allocator)

	case rune:
		if !_type_implicitly_converts(real_type, value.type) {
			return _fail(ts, v, real_type, span)
		}
		prim, ok := underlying_type(real_type).(hir.Primitive_Type)
		if !ok {
			return _fail(ts, v, real_type, span)
		}
		#partial switch prim {
		case .Rune:
			if v < 0 || v > 0x10_ffff {
				return _fail(ts, v, real_type, span)
			}
			real_value = u32(v)
		case .Byte:
			if v < 0 || v > 0xff {
				return _fail(ts, v, real_type, span)
			}
			real_value = u8(v)
		case:
			unreachable()
		}

	case byte:
		real_value = v

	case bool:
		real_value = v
	}

	expr := new(hir.Const_Expr, ts.output.allocator)
	expr^ = {
		span  = span,
		value = real_value,
		type  = real_type,
		unit  = value.unit,
	}
	return hir.Expression(expr), true
}

materialize_primitive :: proc(
	ts: ^Translation_State,
	value: $T,
	span: common.Span,
) -> hir.Expression where intrinsics.type_is_variant_of(hir.Value, T) ||
	T == int {
	prim: hir.Primitive_Type
	when T == int {
		prim = .Int
	}
	when T == i8 {
		prim = .Int8
	}
	when T == u8 {
		prim = .UInt8
	}
	when T == i16 {
		prim = .Int16
	}
	when T == u16 {
		prim = .UInt16
	}
	when T == i32 {
		prim = .Int32
	}
	when T == u32 {
		prim = .UInt32
	}
	when T == i64 {
		prim = .Int64
	}
	when T == u64 {
		prim = .UInt64
	}
	when T == i128 {
		prim = .Int128
	}
	when T == u128 {
		prim = .UInt128
	}
	when T == f16 {
		prim = .Real16
	}
	when T == f32 {
		prim = .Real32
	}
	when T == f64 {
		prim = .Real64
	}
	when T == string {
		prim = .String
	}
	when T == bool {
		prim = .Bool
	}
	when T == exact.Decimal {
		#panic("not supported: exact.Decimal")
	}
	when T == hir.Nil_Of {
		#panic("not supported: Nil_Of")
	}
	when T == hir.Zero_Of {
		#panic("not supported: Zero_Of")
	}
	expr := new(hir.Const_Expr, ts.output.allocator)
	expr^ = {
		span  = span,
		value = i64(value) when T == int else value,
		type  = prim,
	}
	return expr
}

materialize_expression :: proc(
	ts: ^Translation_State,
	value: Eval_Result,
	span: common.Span,
	as_type: Comptime_Type = nil,
) -> (
	hir.Expression,
	bool,
) {
	switch value in value {
	case Comptime_Value:
		return materialize_value(ts, value, span, as_type.(hir.Type) or_else nil)
	case hir.Expression:
		return value, true
	case Placeholder:
		diagnostics.emit(.Symbol_Not_Operand, span, "_ is not valid in this context")
	case ^resolver.Import:
		diagnostics.emit(
			.Symbol_Not_Operand,
			span,
			"this is an import, which is not a valid as a value",
		)
	case ^resolver.Builtin:
		diagnostics.emit(
			.Symbol_Not_Operand,
			span,
			"this is a builtin that is not valid as a value",
		)
	}

	return nil, false
}

_materialize_decimal :: proc(
	target: hir.Fixed_Decimal,
	value: exact.Rat,
	spec: Flexible_Type,
) -> (
	hir.Value,
	bool,
) {
	result := exact.rat_to_decimal_rounded(value, int(target.scale))

	switch spec.affinity {
	case .Rational:
	// inexact ok; nothing special to check
	case .Unsigned_Integer, .Integer:
		if target.scale < 0 {
			// check that the value is divisible by 10^scale
			divisor := exact.int_pow_int(i128(10), uint(-target.scale), context.temp_allocator)
			remainder := exact.rem(value.numerator, divisor, context.temp_allocator)
			if !exact.is_zero(remainder) {
				return nil, false
			}
		}
	case .Decimal:
		if !exact.eq(
			exact.decimal_to_rat(result, context.temp_allocator),
			value,
			context.temp_allocator,
		) {
			return nil, false
		}
	case .Binary_Float:
		return nil, false
	case .Any_Zero:
		return exact.Decimal{i128(0), int(target.scale)}, true
	case .Boolean, .String, .Rune, .Byte, .Nil:
		unreachable()
	}

	if exact.decimal_digit_count(result.significand) > int(target.digits) {
		return nil, false
	}

	return result, true
}

_materialize_primitive_number :: proc(
	prim: hir.Primitive_Type,
	value: exact.Rat,
) -> (
	hir.Value,
	bool,
) {
	switch prim {
	case .Real64:
		return exact.to_float(value, f64), true
	case .Real32:
		return exact.to_float(value, f32), true
	case .Real16:
		return exact.to_float(value, f16), true

	case .Int128:
		return exact.to_int(value, i128)
	case .Int64, .Int:
		return exact.to_int(value, i64)
	case .Int32:
		return exact.to_int(value, i32)
	case .Int16:
		return exact.to_int(value, i16)
	case .Int8:
		return exact.to_int(value, i8)
	case .UInt128:
		return exact.to_int(value, u128)
	case .UInt64:
		return exact.to_int(value, u64)
	case .UInt32, .Rune:
		return exact.to_int(value, u32)
	case .UInt16:
		return exact.to_int(value, u16)
	case .UInt8, .Byte:
		return exact.to_int(value, u8)

	case .AnyDecimal:
		panic("TODO: materializing into AnyDecimal")

	case .Boolean, .String, .TypeID, .Any, .RawPtr:
		return nil, false
	}

	unreachable()
}
