package analysis

import "base:builtin"
import "core:fmt"
import "core:io"
import "core:math/big"
import "core:reflect"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"
import "../units"


MAX_VIEW_DIMENSIONS :: 16


build_type :: proc(
	ts: ^Translation_State,
	type_ast: ast.Type_Expression,
	scope: resolver.Scope,
) -> (
	hir.Type,
	bool,
) {
	switch node in type_ast {
	case ^ast.Simple_Type:
		#partial switch symbol in resolve(ts, scope, node.type) {
		case ^resolver.Builtin:
			if primitive, ok := _primitive_type_from_builtin(symbol); ok {
				return primitive, true
			} else if symbol.kind == .Parametric_Type {
				diagnostics.emit(
					.Missing_Type_Arguments,
					node.span,
					"builtin type '%s' requires arguments",
					node.type,
				)
				return nil, false
			}
		case ^resolver.Type_Alias:
			if symbol.hir != nil {
				return symbol.hir, true
			}
		case ^resolver.Struct_Type:
			if symbol.hir != nil {
				return symbol.hir, true
			}
		case ^resolver.Enum_Type:
			if symbol.hir != nil {
				return symbol.hir, true
			}
		case ^resolver.Distinct_Type:
			if symbol.hir != nil {
				return symbol.hir, true
			}
		case nil:
			return nil, false
		case:
			diagnostics.emit(.Invalid_Type_Name, node.span, "'%s' does not name a type", node.type)
			return nil, false
		}
		// Consider: maybe this fallback doesn't need a particular diagnostic...
		// It should have already emitted an error
		diagnostics.emit(.Invalid_Type_Name, node.span, "'%s' names an incomplete type", node.type)


	case ^ast.Type_With_Args:
		symbol := resolve(ts, scope, node.base)
		builtin, is_builtin := symbol.(^resolver.Builtin)
		if is_builtin && builtin.kind == .Parametric_Type {
			return _build_parametric_builtin_type(ts, builtin, node, scope)
		} else {
			if symbol != nil {
				diagnostics.emit(
					.Not_Parametric_Type,
					node.base.span,
					"'%s' is not a parametric type",
					node.base,
				)
			}
			return nil, false
		}

	// TEMP: Decimal is hard-coded as the only parametric type

	case ^ast.Generic_Type:
		bound: hir.Type
		if node.bound != nil {
			bound_ok: bool
			bound, bound_ok = build_type(ts, node.bound, scope)
			if !bound_ok {
				return nil, false
			}
		}

		generic := new(hir.Generic_Type, ts.output.allocator)
		generic^ = {
			name  = node.name.id,
			bound = bound,
		}
		return generic, true

	case ^ast.Optional_Type:
		base, ok := build_type(ts, node.base, scope)
		if !ok {
			return nil, false
		}

		optional := new(hir.Optional_Type, ts.output.allocator)
		optional.base = base
		return optional, true

	case ^ast.Pointer_Type:
		to, ok := build_type(ts, node.to, scope)
		if !ok {
			return nil, false
		}

		pointer := new(hir.Pointer_Type, ts.output.allocator)
		pointer^ = {
			to        = to,
			ownership = node.ownership,
		}
		return pointer, true

	case ^ast.Static_Array_Type:
		elem, ok := build_type(ts, node.elem, scope)
		if !ok {
			return nil, false
		}

		shape := make([]int, len(node.shape), ts.output.allocator)
		shape_ok := true
		for expr, i in node.shape {
			size, ok := eval_const_int(ts, expr, scope)
			shape[i] = size
			if !ok {
				shape_ok = false
			} else if size < 1 {
				shape_ok = false
				diag := diagnostics.emit(
					.Invalid_Array_Shape,
					ast.span(expr),
					"array shape must be positive along all dimensions",
				)
				diagnostics.note(
					diag,
					"this expression evaluates to %d",
					size,
					disposition = .Negative,
				)
			}
		}

		if !shape_ok {
			return nil, false
		}

		arr := new(hir.Fixed_Array_Type, ts.output.allocator)
		arr^ = {
			elem  = elem,
			shape = shape,
		}
		return arr, true

	case ^ast.Dynamic_Array_Type:
		elem, ok := build_type(ts, node.elem, scope)
		if !ok {
			return nil, false
		}

		arr := new(hir.Dynamic_Array_Type, ts.output.allocator)
		arr^ = {
			elem = elem,
		}
		return arr, true

	case ^ast.View_Type:
		elem, ok := build_type(ts, node.elem, scope)
		if !ok {
			return nil, false
		}

		dimensions, dims_ok := eval_const_int(ts, node.dimensions, scope)
		if !dims_ok {
			return nil, false
		} else if dimensions < 1 || dimensions > MAX_VIEW_DIMENSIONS {
			diag := diagnostics.emit(
				.Invalid_Array_Shape,
				ast.span(node.dimensions),
				"view must have between 1 and %d dimensions",
				MAX_VIEW_DIMENSIONS,
			)
			diagnostics.note(
				diag,
				"this expression evaluates to %d",
				dimensions,
				disposition = .Negative,
			)
			return nil, false
		}

		arr := new(hir.View_Type, ts.output.allocator)
		arr^ = {
			elem       = elem,
			dimensions = dimensions,
			ownership  = node.ownership,
		}
		return arr, true

	case ^ast.Type_With_Tags:
		base, ok := build_type(ts, node.base, scope)
		if !ok {
			return nil, false
		}

		tags := make([]^hir.Fact, len(node.tags), ts.output.allocator)
		for tag, index in node.tags {
			symbol := resolve(ts, scope, tag)
			if symbol == nil {
				return nil, false
			}

			panic("TODO: tagged type")
		}

		tagged := new(hir.Tagged_Type, ts.output.allocator)
		tagged^ = {
			base = base,
			tags = tags,
		}
		return tagged, true

	case nil:
	}

	return nil, false
}

_build_parametric_builtin_type :: proc(
	ts: ^Translation_State,
	builtin: ^resolver.Builtin,
	node: ^$T,
	scope: resolver.Scope,
) -> (
	hir.Type,
	bool,
) where T == ast.Type_With_Args ||
	T == ast.Callish_Expr {
	assert(builtin.kind == .Parametric_Type)
	#partial switch builtin.id {
	case .Decimal:
		if len(node.args) != 2 {
			diagnostics.emit(
				.Type_Argument_Count_Mismatch,
				node.span,
				"'%s' expects 2 type arguments, got %d",
				builtin.name,
				len(node.args),
			)
			return nil, false
		}

		digits: int
		scale: int
		args_ok := true
		for arg, index in node.args {
			if arg.name != nil {
				diagnostics.emit(
					.Named_Type_Argument,
					arg.span,
					"type arguments must be positional",
				)
				args_ok = false
				continue
			}

			argument_value, argument_ok := eval_const_int(ts, arg.expr, scope)

			if !argument_ok {
				args_ok = false
				continue
			}

			if index == 0 {
				digits = argument_value
			} else {
				scale = argument_value
			}
		}

		if !args_ok {
			return nil, false
		}
		if digits <= 0 {
			diagnostics.emit(.Invalid_Decimal_Digits, node.args[0].span, "digits must be positive")
			return nil, false
		}
		if digits > hir.MAX_DECIMAL_DIGITS {
			diagnostics.emit(
				.Invalid_Decimal_Digits,
				node.args[0].span,
				"exceeds maximum digits (%d > %d)",
				digits,
				hir.MAX_DECIMAL_DIGITS,
			)
			return nil, false
		}
		if scale < hir.MIN_DECIMAL_SCALE || scale > hir.MAX_DECIMAL_SCALE {
			diagnostics.emit(
				.Invalid_Decimal_Scale,
				node.args[0].span,
				"decimal scale is outside valid range (%d not_in %d ..= %d)",
				scale,
				hir.MIN_DECIMAL_SCALE,
				hir.MAX_DECIMAL_SCALE,
			)
			return nil, false
		}

		dec_type := hir.Fixed_Decimal {
			digits    = u8(digits),
			scale     = i8(scale),
			magnitude = f32(digits),
		}
		return dec_type, true

	case .Pointer:
		if len(node.args) != 1 {
			diagnostics.emit(
				.Type_Argument_Count_Mismatch,
				node.span,
				"'%s' expects 1 type argument, got %d",
				builtin.name,
				len(node.args),
			)
			return nil, false
		}

		to := eval_type_arg(ts, node.args[0].expr, scope)
		if to == nil {
			return nil, false
		}

		ptr := new(hir.Pointer_Type, ts.output.allocator)
		ptr^ = {
			to        = to,
			ownership = .Unsafe,
		}
		return ptr, true
	}

	fmt.panicf("Builtin parametric type '%s' not implemented", builtin.name)
}

_eval_cast :: proc(
	ts: ^Translation_State,
	new_type: hir.Type,
	operand: Eval_Result,
	full_span, value_span: common.Span,
	kind: hir.Cast_Kind = .Conversion,
) -> hir.Expression {
	switch value in operand {
	case Comptime_Value:
		return materialize_value(ts, value, value_span, new_type) or_else poison(ts, full_span)
	case hir.Expression:
		old_type, unit, _ := hir.type_and_unit(value)

		switch kind {
		case .Conversion:
			if is_pointer(old_type) {
				diag := diagnostics.emit(
					.Invalid_Cast,
					full_span,
					"pointers cannot be cast this way",
				)
				diagnostics.note(
					diag,
					"casting a pointer is an unsafe operation. use core::unsafe.ptr_cast() if needed",
					label = "warning",
					disposition = .Negative,
				)
				return poison(ts, full_span)
			}

			if !can_explicitly_convert(old_type, new_type) {
				diagnostics.emit(
					.Invalid_Cast,
					full_span,
					"cannot convert %s to %s",
					old_type,
					new_type,
				)
				return poison(ts, full_span)
			}
		case .Transmute:
		// TODO: check size
		case .Pointer:
		// unsafe.ptr_cast already checked types, so nothing to do here
		}

		cast_expr := new(hir.Cast_Expr, ts.output.allocator)
		cast_expr^ = {
			span = full_span,
			expr = value,
			to   = new_type,
			type = new_type,
			unit = unit,
			kind = kind,
		}
		return cast_expr
	case ^resolver.Import, ^resolver.Builtin, Placeholder:
		fmt.panicf("you should not call _eval_cast on a %T", reflect.get_union_variant(value))
	}
	return poison(ts, full_span)
}

underlying_type :: proc {
	_realized_underlying_type,
	_comptime_underlying_type,
}
_comptime_underlying_type :: proc(t: Comptime_Type) -> Comptime_Type {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type
	case hir.Type:
		return _realized_underlying_type(comptime_type)
	}
	return t
}
_realized_underlying_type :: proc(t: hir.Type) -> hir.Type {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_underlying_type(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_underlying_type(concrete.base)
	}
	return t
}

types_equal :: proc {
	_realized_types_equal,
	_comptime_types_equal,
}
_comptime_types_equal :: proc(a, b: Comptime_Type) -> bool {
	switch a in a {
	case Flexible_Type:
		b, ok := b.(Flexible_Type)
		return ok && a.affinity == b.affinity
	case hir.Type:
		b, ok := b.(hir.Type)
		return ok && _realized_types_equal(a, b)
	}
	return false
}
_realized_types_equal :: proc(a, b: hir.Type) -> bool {
	switch a in a {
	case hir.Primitive_Type:
		b, ok := b.(hir.Primitive_Type)
		return ok && a == b

	case hir.Fixed_Decimal:
		b, ok := b.(hir.Fixed_Decimal)
		return ok && a.digits == b.digits && a.scale == b.scale

	case ^hir.Struct_Type:
		b, ok := b.(^hir.Struct_Type)
		return ok && a == b

	case ^hir.Enum_Type:
		b, ok := b.(^hir.Enum_Type)
		return ok && a == b

	case ^hir.Distinct_Type:
		b, ok := b.(^hir.Distinct_Type)
		return ok && a == b

	case ^hir.Interface:
		b, ok := b.(^hir.Interface)
		return ok && a == b

	case ^hir.Generic_Type:
		// TODO: Implement generic type equality.
		return false

	case ^hir.Func_Type:
		// TODO: Implement function type equality.
		return false

	case ^hir.Fixed_Array_Type:
		b, ok := b.(^hir.Fixed_Array_Type)
		if !ok || !types_equal(a.elem, b.elem) || len(a.shape) != len(b.shape) {
			return false
		}
		for size, i in a.shape {
			if size != b.shape[i] {
				return false
			}
		}
		return true

	case ^hir.Dynamic_Array_Type:
		b, ok := b.(^hir.Dynamic_Array_Type)
		return ok && types_equal(a.elem, b.elem)

	case ^hir.View_Type:
		b, ok := b.(^hir.View_Type)
		return ok && a.dimensions == b.dimensions && types_equal(a.elem, b.elem)

	case ^hir.Map_Type:
		b, ok := b.(^hir.Map_Type)
		return ok && types_equal(a.key, b.key) && types_equal(a.value, b.value)

	case ^hir.Optional_Type:
		b, ok := b.(^hir.Optional_Type)
		return ok && types_equal(a.base, b.base)

	case ^hir.Pointer_Type:
		b, ok := b.(^hir.Pointer_Type)
		return ok && a.ownership == b.ownership && types_equal(a.to, b.to)

	case ^hir.Tagged_Type:
		b, ok := b.(^hir.Tagged_Type)
		if !ok || !types_equal(a.base, b.base) || len(a.tags) != len(b.tags) {
			return false
		}
		for tag, i in a.tags {
			if tag != b.tags[i] {
				return false
			}
		}
		return true
	}
	return false
}

size_of_type :: proc(type: hir.Type) -> int {
	switch concrete in type {
	case hir.Primitive_Type:
		return PRIMITIVE_TYPE_METADATA[concrete].size_bytes
	case hir.Fixed_Decimal:
		if concrete.magnitude < common.INT64_DECIMAL_MAX_MAGNITUDE {
			return 8
		} else if concrete.magnitude < common.INT128_DECIMAL_MAX_MAGNITUDE {
			return 16
		} else {
			fmt.panicf(
				"decimal type with magnitude = %f is too big, and thus has no size",
				concrete.magnitude,
			)
		}
	case ^hir.Struct_Type:
	case ^hir.Enum_Type:
	case ^hir.Distinct_Type:
		return size_of_type(concrete.underlying)
	case ^hir.Interface:
	case ^hir.Generic_Type:
	case ^hir.Fixed_Array_Type:
	case ^hir.Dynamic_Array_Type:
	case ^hir.View_Type:
	case ^hir.Map_Type:
	case ^hir.Optional_Type:
	case ^hir.Pointer_Type:
		return 8
	case ^hir.Tagged_Type:
		return size_of_type(concrete.base)
	case ^hir.Func_Type:
	}

	fmt.panicf("sizeof not yet implemented for %s", type)
}

is_assignable_to :: proc(dest, value: hir.Type) -> bool {
	// NOTE: this might be more complicated later
	return _type_implicitly_converts(dest, value)
}

is_numeric :: proc {
	_primitive_is_numeric,
	_realized_is_numeric,
	_comptime_is_numeric,
}
_comptime_is_numeric :: proc(t: Comptime_Type) -> bool {
	switch concrete in t {
	case Flexible_Type:
		#partial switch concrete.affinity {
		case .Any_Zero, .Unsigned_Integer, .Integer, .Decimal, .Binary_Float, .Rational:
			return true
		}
	case hir.Type:
		return _realized_is_numeric(concrete)
	}
	return false
}
_realized_is_numeric :: proc(t: hir.Type) -> bool {
	#partial switch concrete in underlying_type(t) {
	case hir.Primitive_Type:
		return _primitive_is_numeric(concrete)
	case hir.Fixed_Decimal:
		return true
	}
	return false
}

is_integer :: proc {
	_realized_is_integer,
	_comptime_is_integer,
}
_comptime_is_integer :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		#partial switch comptime_type.affinity {
		case .Unsigned_Integer, .Integer:
			return true
		}
	case hir.Type:
		return _realized_is_integer(comptime_type)
	}
	return false
}
_realized_is_integer :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_integer(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_integer(concrete.base)
	case hir.Fixed_Decimal:
		return concrete.scale < 0
	case hir.Primitive_Type:
		return PRIMITIVE_TYPE_METADATA[concrete].numeric_class == .Integer
	}
	return false
}

is_decimal :: proc {
	_realized_is_decimal,
	_comptime_is_decimal,
}
_comptime_is_decimal :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type.affinity == .Decimal
	case hir.Type:
		return _realized_is_decimal(comptime_type)
	}
	return false
}
_realized_is_decimal :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case hir.Primitive_Type:
		return concrete == .AnyDecimal
	case ^hir.Distinct_Type:
		return _realized_is_decimal(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_decimal(concrete.base)
	case hir.Fixed_Decimal:
		return concrete.scale != 0
	}
	return false
}

is_binfloat :: proc {
	_realized_is_binfloat,
	_comptime_is_binfloat,
}
_comptime_is_binfloat :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type.affinity == .Binary_Float
	case hir.Type:
		return _realized_is_binfloat(comptime_type)
	}
	return false
}
_realized_is_binfloat :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_binfloat(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_binfloat(concrete.base)
	case hir.Primitive_Type:
		#partial switch concrete {
		case .Real64, .Real32, .Real16:
			return true
		}
	}
	return false
}

is_signed :: proc {
	_realized_is_signed,
	_comptime_is_signed,
}
_comptime_is_signed :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		switch comptime_type.affinity {
		case .Rational, .Integer, .Binary_Float, .Decimal:
			return true
		case .Any_Zero, .Unsigned_Integer:
			// the intended signedness of 'zero' and hex values is a bit dubious,
			// however, you CAN still negate these values internally
			// unfortunately, we don't have enough context to emit a diagnostic
			// because the caller hasn't provided a span
			return true
		case .Nil, .Boolean, .String, .Rune, .Byte:
			return false
		}
	case hir.Type:
		return _realized_is_signed(comptime_type)
	}
	return false
}
_realized_is_signed :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_signed(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_signed(concrete.base)
	case hir.Fixed_Decimal:
		return true
	case hir.Primitive_Type:
		return PRIMITIVE_TYPE_METADATA[concrete].signedness == .Signed
	}
	return false
}

is_boolean :: proc {
	_realized_is_boolean,
	_comptime_is_boolean,
}
_comptime_is_boolean :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type.affinity == .Boolean
	case hir.Type:
		return _realized_is_boolean(comptime_type)
	}
	return false
}
_realized_is_boolean :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_boolean(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_boolean(concrete.base)
	case hir.Primitive_Type:
		return concrete == .Boolean
	}
	return false
}

is_string :: proc {
	_realized_is_string,
	_comptime_is_string,
}
_comptime_is_string :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type.affinity == .String
	case hir.Type:
		return _realized_is_string(comptime_type)
	}
	return false
}
_realized_is_string :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_string(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_string(concrete.base)
	case hir.Primitive_Type:
		return concrete == .String
	}
	return false
}

is_rune :: proc {
	_realized_is_rune,
	_comptime_is_rune,
}
_comptime_is_rune :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return comptime_type.affinity == .Rune
	case hir.Type:
		return _realized_is_rune(comptime_type)
	}
	return false
}
_realized_is_rune :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case ^hir.Distinct_Type:
		return _realized_is_rune(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_rune(concrete.base)
	case hir.Primitive_Type:
		return concrete == .Rune
	}
	return false
}

is_pointer :: proc {
	_realized_is_pointer,
	_comptime_is_pointer,
}
_comptime_is_pointer :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return false
	case hir.Type:
		return _realized_is_pointer(comptime_type)
	}
	return false
}
_realized_is_pointer :: proc(t: hir.Type) -> bool {
	#partial switch concrete in t {
	case hir.Primitive_Type:
		return concrete == .RawPtr
	case ^hir.Distinct_Type:
		return _realized_is_pointer(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_pointer(concrete.base)
	case ^hir.Pointer_Type:
		return true
	}
	return false
}

is_zeroable :: proc {
	_realized_is_zeroable,
	_comptime_is_zeroable,
}
_comptime_is_zeroable :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return true
	case hir.Type:
		return _realized_is_zeroable(comptime_type)
	}
	return false
}
_realized_is_zeroable :: proc(t: hir.Type) -> bool {
	switch concrete in t {
	case hir.Primitive_Type:
		return concrete != .TypeID
	case hir.Fixed_Decimal:
		return true
	case ^hir.Interface:
		return false
	case ^hir.Enum_Type:
		return false
	case ^hir.Struct_Type:
		for field in concrete.fields {
			if !_realized_is_zeroable(field.type) {
				return false
			}
		}
		return true
	case ^hir.Fixed_Array_Type:
		return _realized_is_zeroable(concrete.elem)
	case ^hir.Pointer_Type:
		return concrete.ownership == .Unsafe || concrete.ownership == .Weak
	case ^hir.Distinct_Type:
		return _realized_is_zeroable(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_zeroable(concrete.base)
	case ^hir.Func_Type:
		return false
	case ^hir.Generic_Type:
		panic("calling is_zeroable() on generics is not valid")
	case ^hir.Dynamic_Array_Type:
		return true
	case ^hir.View_Type:
		return true
	case ^hir.Map_Type:
		return true
	case ^hir.Optional_Type:
		return true
	case:
		return true
	}
	return false
}

is_nilable :: proc {
	_realized_is_nilable,
	_comptime_is_nilable,
}
_comptime_is_nilable :: proc(t: Comptime_Type) -> bool {
	switch comptime_type in t {
	case Flexible_Type:
		return true
	case hir.Type:
		return _realized_is_nilable(comptime_type)
	}
	return false
}
_realized_is_nilable :: proc(t: hir.Type) -> bool {
	switch concrete in t {
	case ^hir.Interface,
	     ^hir.Enum_Type,
	     ^hir.Struct_Type,
	     ^hir.Fixed_Array_Type,
	     hir.Fixed_Decimal,
	     ^hir.Func_Type:
		return false
	case ^hir.Pointer_Type:
		return concrete.ownership == .Unsafe || concrete.ownership == .Weak
	case ^hir.Distinct_Type:
		return _realized_is_nilable(concrete.underlying)
	case ^hir.Tagged_Type:
		return _realized_is_nilable(concrete.base)
	case hir.Primitive_Type:
		return concrete == .Any || concrete == .RawPtr
	case ^hir.Generic_Type:
	case ^hir.Dynamic_Array_Type:
		return true
	case ^hir.View_Type:
		return true
	case ^hir.Map_Type:
		return true
	case ^hir.Optional_Type:
		return true
	case:
		unreachable()
	}
	return false
}

_is_sized_unsigned_int :: proc(type: Comptime_Type) -> bool {
	if t, ok := util.chain_extract(underlying_type(type), hir.Type, hir.Primitive_Type); ok {
		return t in bit_set[hir.Primitive_Type]{.UInt128, .UInt64, .UInt32, .UInt16, .UInt8}
	}
	return false
}

is_condition :: proc(type: hir.Type) -> bool {
	#partial switch ct in type {
	case hir.Primitive_Type:
		return ct == .Boolean
	case ^hir.Optional_Type:
		return true
	case ^hir.Pointer_Type:
		return ct.ownership == .Weak
	}
	return false
}

type_supports_binop :: proc(type: Comptime_Type, op: common.Binary_Op) -> bool {
	op_compat := OP_CATEGORY_DEFS[_op_category_of(type)]
	return op in op_compat.supported_binops
}

fmt_comptime_type :: proc(fi: ^fmt.Info, arg: any, verb: rune) -> bool {
	assert(arg.id == Comptime_Type)
	switch verb {
	case 's', 'v':
		write_comptime_type(fi.writer, (cast(^Comptime_Type)arg.data)^)
		return true
	}

	return false
}

fmt_realized_type :: proc(fi: ^fmt.Info, arg: any, verb: rune) -> bool {
	assert(arg.id == hir.Type)
	switch verb {
	case 's', 'v':
		write_type(fi.writer, (cast(^hir.Type)arg.data)^)
		return true
	}

	return false
}

write_comptime_type :: proc {
	write_type,
	_comptime_write_type,
}
_comptime_write_type :: proc(w: io.Writer, type: Comptime_Type) {
	switch type in type {
	case Flexible_Type:
		switch type.affinity {
		case .Nil:
			io.write_string(w, "flexible nil")
		case .Any_Zero:
			io.write_string(w, "flexible zero")
		case .Unsigned_Integer:
			io.write_string(w, "flexible unsigned integer")
		case .Integer:
			io.write_string(w, "flexible integer")
		case .Decimal:
			io.write_string(w, "flexible decimal")
		case .Binary_Float:
			io.write_string(w, "flexible binary float")
		case .Rational:
			io.write_string(w, "flexible rational number")
		case .Boolean:
			io.write_string(w, "flexible boolean")
		case .String:
			io.write_string(w, "flexible string")
		case .Rune:
			io.write_string(w, "flexible rune")
		case .Byte:
			io.write_string(w, "flexible byte")
		}
	case hir.Type:
		write_type(w, type)
	}
}

write_type :: proc(w: io.Writer, type: hir.Type) {
	switch type in type {
	case hir.Primitive_Type:
		io.write_string(w, reflect.enum_string(type))

	case hir.Fixed_Decimal:
		io.write_string(w, "Decimal(")
		if type.magnitude > f32(type.digits) {
			io.write_rune(w, '~')
		}
		io.write_int(w, int(type.digits))
		io.write_string(w, ", ")
		io.write_int(w, int(type.scale))
		io.write_rune(w, ')')

	case ^hir.Struct_Type:
		io.write_string(w, string(type.name.id))
	case ^hir.Enum_Type:
		io.write_string(w, string(type.name.id))
	case ^hir.Distinct_Type:
		io.write_string(w, string(type.name.id))
	case ^hir.Interface:
		io.write_string(w, string(type.name.id))
	case ^hir.Func_Type:
		io.write_string(w, "func(")
		for param, i in type.params {
			if i > 0 {
				io.write_string(w, ", ")
			}
			write_type(w, param.type)
			switch unit in param.unit {
			case hir.Indeterminate_Unit:
				if unit == .Flexible {
					io.write_string(w, " | _")
				}
			case units.Compound_Unit:
				io.write_string(w, " | ")
				units.write_compound_unit(w, unit)
			}
		}
		io.write_string(w, ")")
		if type.ret != nil || type.err != nil {
			io.write_string(w, " -> ")
			if ret := type.ret; ret != nil {
				write_type(w, ret.type)
				switch unit in ret.unit {
				case hir.Indeterminate_Unit:
					if unit == .Flexible {
						io.write_string(w, " | _")
					}
				case units.Compound_Unit:
					io.write_string(w, " | ")
					units.write_compound_unit(w, unit)
				}
			}
		}
		if type.err != nil {
			io.write_string(w, " ! ")
			write_type(w, type.err)
		}
	// TODO: require expr

	case ^hir.Fixed_Array_Type:
		io.write_rune(w, '[')
		for size, i in type.shape {
			if i > 0 {
				io.write_string(w, ", ")
			}
			io.write_int(w, int(size))
		}
		io.write_rune(w, ']')
		write_type(w, type.elem)

	case ^hir.Dynamic_Array_Type:
		io.write_string(w, "[dynamic]")
		write_type(w, type.elem)

	case ^hir.View_Type:
		io.write_rune(w, '[')
		if type.dimensions > 1 {
			io.write_rune(w, '#')
			io.write_int(w, type.dimensions)
		}
		io.write_rune(w, ']')
		write_type(w, type.elem)

	case ^hir.Map_Type:
		io.write_string(w, "map[")
		write_type(w, type.key)
		io.write_rune(w, ']')
		write_type(w, type.value)

	case ^hir.Optional_Type:
		io.write_rune(w, '?')
		write_type(w, type.base)

	case ^hir.Pointer_Type:
		switch type.ownership {
		case .Borrow:
			io.write_rune(w, '^')
		case .Owned:
			io.write_string(w, "owned ")
		case .Shared:
			io.write_string(w, "shared ")
		case .Weak:
			io.write_string(w, "weak ")
		case .Unsafe:
			io.write_string(w, "unsafe.Pointer(")
		}
		write_type(w, type.to)
		if type.ownership == .Unsafe {
			io.write_rune(w, ')')
		}

	case ^hir.Tagged_Type:
		write_type(w, type.base)
		for tag in type.tags {
			// TODO
		}

	case ^hir.Generic_Type:
		io.write_string(w, "$")
		io.write_string(w, string(type.name))
		if type.bound != nil {
			io.write_string(w, "/")
			write_type(w, type.bound)
		}

	case:
		io.write_string(w, "⟪missing type⟫")
	}
}
