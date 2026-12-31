package lowering

import "base:intrinsics"
import "core:fmt"
import "core:log"
import "core:math/big"
import "core:reflect"
import "core:slice"

import "../../common"
import "../../common/exact"
import "../../util"
import "../analysis"
import "../diagnostics"
import "../hir"
import "../mir"

_lower_expression :: proc(fb: ^Func_Builder, expr: hir.Expression) -> mir.Operand {
	switch node in expr {
	case ^hir.Evaluate_Once:
		if result, exists := fb.once_results[node.key]; exists {
			return result
		} else {
			result := _lower_expression(fb, node.expr)
			fb.once_results[node.key] = result
			return result
		}

	case ^hir.Const_Expr:
		return _lower_constant(fb, node)

	case ^hir.Var_Expr:
		#partial switch referenced in node.references {
		case ^hir.Local_Variable:
			return fb.vars_by_sym_id[referenced.id]
		case ^hir.Global_Variable:
			return mir.Global_Var{mir.Global_Var_ID(referenced.id)}
		case ^hir.Formal_Parameter:
			return fb.params_by_sym_id[referenced.id]
		}
		fmt.panicf(
			"mir lowering does not support variables referencing %T",
			reflect.get_union_variant(node.references),
		)

	case ^hir.Unary_Expr:
		switch node.op {
		case .Positive:
			return _lower_expression(fb, node.expr)
		case .Negate:
			base := _lower_expression(fb, node.expr)
			dest, out := _new_tmp(fb, node.type)
			_append_ops(fb, mir.Negate{dest = dest, value = base})
			return out
		case .Not:
			base := _lower_expression(fb, node.expr)
			dest, out := _new_tmp(fb, node.type)
			_append_ops(fb, mir.Logical_Not{dest = dest, value = base})
			return out
		case .Bitwise_Complement:
			base := _lower_expression(fb, node.expr)
			dest, out := _new_tmp(fb, node.type)
			_append_ops(fb, mir.Bitwise_Complement{dest = dest, value = base})
			return out
		}

	case ^hir.Binop_Expr:
		return _lower_binop(fb, node)

	case ^hir.Power_Expr:
		if node.exponent == 0 {
			return mir.Constant(f64(1))
		}
		type, _, ok := hir.type_and_unit(node.base)
		assert(ok, "expected type on lhs of ** operator")
		base := _lower_expression(fb, node.base)
		mode := _arithmetic_mode(fb, node.base)
		result := base

		BITS_IN_EXP :: size_of(type_of(node.exponent)) * 8
		bit_count := BITS_IN_EXP - intrinsics.count_leading_zeros(node.exponent)
		for offset in 1 ..< bit_count {
			bit_index := bit_count - offset - 1
			bit := (node.exponent >> u8(bit_index)) & 1

			next_result, res := _new_tmp(fb, type)
			_append_ops(fb, mir.Mul{mode = mode, dest = next_result, lhs = result, rhs = result})
			result = res

			if bit == 1 {
				next_square, sq := _new_tmp(fb, type)
				_append_ops(fb, mir.Mul{mode = mode, dest = next_square, lhs = result, rhs = base})
				result = sq
			}
		}

		return result

	case ^hir.Unit_Reinterpret_Expr:
		return _lower_expression(fb, node.expr)

	case ^hir.Cast_Expr:
		expr := _lower_expression(fb, node.expr)
		type, _, ok := hir.type_and_unit(node.expr)
		assert(ok)
		dest, out := _new_tmp(fb, type)
		_append_ops(
			fb,
			mir.Convert {
				dest = dest,
				value = expr,
				type = lower_type(fb.ctx, node.to),
				style = .Transmute if node.kind == .Transmute else .Semantic,
			},
		)
		return out

	case ^hir.Dereference_Expr:
		return _build_place(fb, _lower_expression(fb, node.expr), mir.Dereference{})

	case ^hir.Field_Access_Expr:
		return _build_place(
			fb,
			_lower_expression(fb, node.base),
			mir.Field_Of{field = node.field.id},
		)

	case ^hir.Index_Expr:
		collection := _lower_expression(fb, node.collection)
		assert(len(node.args) == 1, "TODO: multidimensional index exprs")

		coll_type, _, _ := hir.type_and_unit(node.collection)

		switch concrete in analysis.underlying_type(coll_type) {
		case hir.Primitive_Type:
			if concrete == .String {
				switch arg in node.args[0] {
				case hir.Expression:
					return lower_as_runtime_call(
						fb,
						"raw_string_index",
						collection,
						_lower_expression(fb, arg),
					)

				case ^hir.Index_Slice:
					return lower_as_runtime_call(
						fb,
						"raw_string_slice",
						collection,
						_lower_expression(fb, arg.start),
						_lower_expression(fb, arg.end),
						_lower_expression(fb, arg.step),
					)
				}
			} else {
				fmt.panicf("cannot take an index of %s (@%s)", coll_type, node.span)
			}

		case ^hir.Fixed_Array_Type:
			switch arg in node.args[0] {
			case hir.Expression:
				return _build_place(
					fb,
					collection,
					mir.Index_Of{index = mir.as_primitive_operand(_lower_expression(fb, arg))},
				)
			case ^hir.Index_Slice:
				// FIXME: this relies on implicit conversions in C
				start := _lower_expression(fb, arg.start)
				end := _lower_expression(fb, arg.end)
				step := _lower_expression(fb, arg.step)

				arr_as_ptr := hir.Pointer_Type {
					to        = concrete.elem,
					ownership = .Unsafe,
				}
				base_w, base_r := _new_tmp(fb, &arr_as_ptr)
				naive_length_w, naive_length_r := _new_tmp(fb, hir.Primitive_Type.UInt64)
				_append_ops(
					fb,
					mir.Sub {
						mode = {type = .UInt64},
						dest = naive_length_w,
						lhs = end,
						rhs = start,
					},
					mir.Get_Addr {
						dest = base_w,
						of = _build_place(
							fb,
							collection,
							mir.Index_Of{mir.as_primitive_operand(start)},
						),
					},
				)

				length: mir.Operand
				if step_const, ok := step.(mir.Constant); ok && mir.get_int(step_const) == 1 {
					length = naive_length_r
				} else {
					real_length_w, real_length_r := _new_tmp(fb, hir.Primitive_Type.UInt64)
					_append_ops(
						fb,
						mir.Div {
							mode = {type = .UInt64},
							dest = real_length_w,
							lhs = naive_length_r,
							rhs = step,
						},
					)
				}

				view := _new_mut_tmp(fb, node.type)
				_append_ops(
					fb,
					mir.Set{dest = _build_place(fb, view, mir.Field_Of{"data"}), value = base_r},
					mir.Set {
						dest = _build_place(fb, view, mir.Field_Of{"size"}),
						value = naive_length_r,
					},
					mir.Mul {
						mode = {type = .UInt64},
						dest = _build_place(fb, view, mir.Field_Of{"stride"}),
						lhs = step,
						rhs = mir.Constant(u64(analysis.size_of_type(concrete.elem))),
					},
				)
				return view
			}

		case ^hir.Dynamic_Array_Type:
			switch arg in node.args[0] {
			case hir.Expression:
				idx := _lower_expression(fb, arg)
				return _build_place(
					fb,
					lower_as_runtime_call(
						fb,
						"raw_dynarray_index",
						collection,
						idx,
						mir.Constant(u64(analysis.size_of_type(concrete.elem))),
					),
					mir.Pointer_Cast{{lower_type(fb.ctx, concrete.elem)}},
					mir.Dereference{},
				)
			case ^hir.Index_Slice:
				start := _lower_expression(fb, arg.start)
				end := _lower_expression(fb, arg.end)
				by := _lower_expression(fb, arg.step)
				return lower_as_runtime_call(
					fb,
					"raw_dynarray_slice",
					collection,
					start,
					end,
					by,
					mir.Constant(u64(analysis.size_of_type(concrete.elem))),
				)
			}

		case ^hir.View_Type:
			assert(concrete.dimensions == 1, "multidimensional views not yet supported")
			switch arg in node.args[0] {
			case hir.Expression:
				idx := _lower_expression(fb, arg)
				return _build_place(
					fb,
					lower_as_runtime_call(fb, "raw_view1_index", collection, idx),
					mir.Pointer_Cast{{lower_type(fb.ctx, concrete.elem)}},
					mir.Dereference{},
				)
			case ^hir.Index_Slice:
				start := _lower_expression(fb, arg.start)
				end := _lower_expression(fb, arg.end)
				by := _lower_expression(fb, arg.step)
				return lower_as_runtime_call(fb, "raw_view1_slice", collection, start, end, by)
			}

		case ^hir.Map_Type:

		case hir.Fixed_Decimal,
		     ^hir.Struct_Type,
		     ^hir.Enum_Type,
		     ^hir.Distinct_Type,
		     ^hir.Interface,
		     ^hir.Generic_Type,
		     ^hir.Optional_Type,
		     ^hir.Pointer_Type,
		     ^hir.Tagged_Type,
		     ^hir.Func_Type:
			fmt.panicf("cannot take an index of %s", coll_type)
		}
		fmt.panicf("TODO: lowering index of %s", coll_type)

	case ^hir.Enum_Value:
	case ^hir.Move_Expr:
		// TODO: this factors into escape analysis, but that's it
		return _lower_expression(fb, node.expr)

	case ^hir.Intrinsic_Call_Expr:
		// TODO: some intrinsics lower to other calls at this point (e.g. len)
		args := make([]mir.Operand, len(node.args))
		for src_arg, i in node.args {
			args[i] = _lower_expression(fb, src_arg)
		}

		for rt in RUNTIME_INTRINSICS {
			if node.intrinsic == rt.from {
				return lower_as_runtime_call(fb, rt.to, ..args)
			}
		}

		call_op := mir.Intrinsic {
			id   = node.intrinsic,
			args = args,
		}

		if node.type != nil {
			dest, out := _new_tmp(fb, node.type)
			call_op.dest = dest
			_append_ops(fb, call_op)
			return out
		} else {
			_append_ops(fb, call_op)
			return nil
		}

	case ^hir.Recover_Expr:

	case ^hir.Static_Call_Expr:
		args := make([]mir.Operand, len(node.args))
		for src_arg, i in node.args {
			args[i] = _lower_expression(fb, src_arg)
		}

		call_op := mir.Call {
			args = args,
		}

		switch fn in node.func {
		case ^hir.Func_Definition:
			call_op.func = fn.id
		case ^hir.Foreign_Function:
			call_op.func = fn.link_name
		}

		if node.type != nil {
			dest, out := _new_tmp(fb, node.type)
			call_op.dest = dest
			_append_ops(fb, call_op)
			return out
		} else {
			_append_ops(fb, call_op)
			return nil
		}

	case ^hir.Dynamic_Call_Expr:

	case ^hir.Condition_Expr:
		result := _new_mut_tmp(fb, node.type)
		before := fb.current_block_id

		true_block := _new_block(fb)
		fb.current_block_id = true_block
		true_value := _lower_expression(fb, node.if_true)
		_append_ops(fb, mir.Set{dest = result, value = true_value})

		false_block := _new_block(fb)
		fb.current_block_id = false_block
		false_value := _lower_expression(fb, node.if_false)
		_append_ops(fb, mir.Set{dest = result, value = false_value})

		after := _new_block(fb)

		fb.current_block_id = before
		_lower_condition(fb, node.condition, true_block, false_block)
		_end_block(fb, mir.Jump{after}, true_block)
		_end_block(fb, mir.Jump{after}, false_block)

		fb.current_block_id = after
		return result

	case ^hir.Address_Of_Expr:

	case ^hir.Ptr_Add_Expr:
		ptr := _lower_expression(fb, node.ptr)
		offset := _lower_expression(fb, node.offset)

		return _build_place(
			fb,
			ptr,
			mir.Byte_Offset {
				offset = mir.as_primitive_operand(offset),
				end_type = lower_type(fb.ctx, node.type),
			},
		)


	case ^hir.Unit_Conversion_Expr:
	case ^hir.Static_Func_Expr:
	case hir.Type:
	case ^hir.Poison:
		panic("poison expression encountered during MIR lowering")
	case nil:
		panic("unexpected nil expression encountered during MIR lowering")
	}

	diagnostics.emit(
		.Not_Implemented,
		hir.span(expr),
		"MIR lowering not yet implemented for %T",
		reflect.get_union_variant(expr),
	)
	panic("fatal missing implementation")
}

_build_place :: proc(
	fb: ^Func_Builder,
	base: mir.Operand,
	steps: ..mir.Projection_Step,
) -> mir.Place {
	switch expr in base {
	case mir.Constant:
		panic("constants are not valid bases of a Place")
	case mir.Temp, mir.Local_Var, mir.Global_Var, mir.Parameter:
		return mir.Place {
			base = mir.as_place_base(expr),
			projection = slice.clone(steps, allocator = fb.ctx.allocator),
		}
	case mir.Place:
		return mir.Place {
			base = expr.base,
			projection = slice.concatenate(
				[][]mir.Projection_Step{expr.projection, steps},
				allocator = fb.ctx.allocator,
			),
		}
	}

	unreachable()
}

_one :: proc(fb: ^Func_Builder, t: hir.Type) -> mir.Operand {
	#partial switch type in t {
	case hir.Fixed_Decimal:
		return mir.Constant(i64(1))
	case hir.Primitive_Type:
		switch type {
		case .Int128:
			return mir.Constant(i128(1))
		case .UInt128:
			return mir.Constant(u128(1))
		case .Int64:
			return mir.Constant(i64(1))
		case .UInt64:
			return mir.Constant(u64(1))
		case .Int32:
			return mir.Constant(i32(1))
		case .UInt32:
			return mir.Constant(u32(1))
		case .Int16:
			return mir.Constant(i16(1))
		case .UInt16:
			return mir.Constant(u16(1))
		case .Int8:
			return mir.Constant(i8(1))
		case .UInt8:
			return mir.Constant(u8(1))
		case .Real64:
			return mir.Constant(f64(1))
		case .Real32:
			return mir.Constant(f32(1))
		case .Real16:
			return mir.Constant(f16(1))
		case .Boolean:
			return mir.Constant(true)
		case .Int, .String, .Rune, .Byte, .TypeID, .Any, .AnyDecimal, .RawPtr:
		}
	}
	fmt.panicf("unsupported type for one: %s", t)
}

_lower_constant :: proc(fb: ^Func_Builder, constant: ^hir.Const_Expr) -> mir.Operand {
	switch value in constant.value {
	case exact.Decimal:
		as_int, ok := exact.to_int({value.significand, i128(1)}, i128)
		assert(ok)
		if dec_type, is_dec := constant.type.(hir.Fixed_Decimal); is_dec {
			mag := dec_type.magnitude
			if mag == 0 {
				log.warnf(
					"encountered a decimal constant without its magnitude set (at %s)",
					constant.span,
				)
				mag = f32(dec_type.digits)
			}
			if mag < common.INT64_DECIMAL_MAX_MAGNITUDE {
				return mir.Constant(i64(as_int))
			} else if mag < common.INT128_DECIMAL_MAX_MAGNITUDE {
				return mir.Constant(i128(as_int))
			} else {
				fmt.panicf("decimal constant is too big: magnitude = %f", mag)
			}
		}
		return mir.Constant(as_int)
	case i128:
		return mir.Constant(value)
	case u128:
		return mir.Constant(value)
	case i64:
		return mir.Constant(value)
	case u64:
		return mir.Constant(value)
	case i32:
		return mir.Constant(value)
	case u32:
		return mir.Constant(value)
	case i16:
		return mir.Constant(value)
	case u16:
		return mir.Constant(value)
	case i8:
		return mir.Constant(value)
	case u8:
		return mir.Constant(value)
	case f64:
		return mir.Constant(value)
	case f32:
		return mir.Constant(value)
	case f16:
		return mir.Constant(value)
	case string:
		return mir.Constant(value)
	case bool:
		return mir.Constant(value)
	case hir.Nil_Of:
		assert(analysis.is_nilable(constant.type))
		return mir.Constant(nil)
	case hir.Zero_Of:
		#partial switch underlying in analysis.underlying_type(constant.type) {
		case hir.Primitive_Type:
			switch underlying {
			case .Boolean:
				return mir.Constant(false)
			case .Byte:
				return mir.Constant(u8(0))
			case .Rune:
				return mir.Constant(u32(0))
			case .Any:
				return mir.Constant(nil)
			case .String:
				return mir.Constant("")
			case .AnyDecimal:
			// TODO
			case .TypeID, .RawPtr:
			// intentionally blank; should panic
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
			     .Real16:
				return _materialize_number(fb, exact.RAT_ZERO, underlying)
			}
		case hir.Fixed_Decimal:
			return _materialize_number(fb, exact.RAT_ZERO, underlying)
		case ^hir.Optional_Type,
		     ^hir.Pointer_Type,
		     ^hir.Map_Type,
		     ^hir.View_Type,
		     ^hir.Dynamic_Array_Type:
			return mir.Constant(nil)
		case ^hir.Fixed_Array_Type:
			if analysis.is_zeroable(underlying.elem) {
				tmp := _new_mut_tmp(fb, underlying)
				_append_ops(fb, mir.Clear{tmp})
				return tmp
			}
		case ^hir.Struct_Type:
			if analysis.is_zeroable(hir.Type(underlying)) {
				tmp := _new_mut_tmp(fb, underlying)
				_append_ops(fb, mir.Clear{tmp})
				return tmp
			}
		}
	}
	fmt.panicf(
		"cannot lower %T as a constant of type %s",
		reflect.get_union_variant(constant.value),
		constant.type,
	)
}

_materialize_number :: proc(fb: ^Func_Builder, value: exact.Rat, type: hir.Type) -> mir.Constant {
	if dec_type, ok := type.(hir.Fixed_Decimal); ok {
		factor := exact.int_pow_int(
			exact.Int(10),
			uint(abs(int(dec_type.scale))),
			context.temp_allocator,
		)
		result: exact.Int
		if dec_type.scale >= 0 {
			result = exact.int_div_half_even(
				exact.mul(value.numerator, factor, context.temp_allocator),
				value.denominator,
				fb.ctx.allocator,
			)
		} else {
			result = exact.int_div_half_even(
				value.numerator,
				exact.mul(value.denominator, factor, context.temp_allocator),
				fb.ctx.allocator,
			)
		}

		switch integer in result {
		case i128:
			if i128(min(i64)) <= integer && integer <= i128(max(i64)) {
				return i64(integer)
			} else {
				return integer
			}
		case ^big.Int:
			panic("the value shouldn't be this big")
		}
		unreachable()
	}

	if analysis.is_binfloat(type) {
		prim_type := analysis.underlying_type(type).(hir.Primitive_Type)
		#partial switch prim_type {
		case .Real64:
			return mir.Constant(exact.to_float(value, f64))
		case .Real32:
			return mir.Constant(exact.to_float(value, f32))
		case .Real16:
			return mir.Constant(exact.to_float(value, f16))
		}
		unreachable()
	}

	if analysis.is_integer(type) {
		assert(exact.is_one(value.denominator))
		prim_type := analysis.underlying_type(type).(hir.Primitive_Type)
		#partial switch prim_type {
		case .Int128:
			return mir.Constant(_exact_int_get(value.numerator, i128))
		case .Int64, .Int:
			return mir.Constant(_exact_int_get(value.numerator, i64))
		case .Int32:
			return mir.Constant(_exact_int_get(value.numerator, i32))
		case .Int16:
			return mir.Constant(_exact_int_get(value.numerator, i16))
		case .Int8:
			return mir.Constant(_exact_int_get(value.numerator, i8))
		case .UInt128:
			return mir.Constant(_exact_int_get(value.numerator, u128))
		case .UInt64:
			return mir.Constant(_exact_int_get(value.numerator, u64))
		case .UInt32:
			return mir.Constant(_exact_int_get(value.numerator, u32))
		case .UInt16:
			return mir.Constant(_exact_int_get(value.numerator, u16))
		case .UInt8:
			return mir.Constant(_exact_int_get(value.numerator, u8))
		}
		unreachable()
	}

	primitive := analysis.underlying_type(type).(hir.Primitive_Type)
	if primitive == .Byte {
		assert(exact.is_one(value.denominator))
		return mir.Constant(_exact_int_get(value.numerator, u8))
	}
	unreachable()
}

_power_of_ten :: proc(#any_int exp: int, type: mir.Primitive_Type) -> mir.Constant {
	assert(exp >= 0)
	po10 := exact.pow(exact.Int(10), uint(exp), context.temp_allocator)
	#partial switch type {
	case .Int128:
		return _exact_int_get(po10, i128)
	case .Int64:
		return _exact_int_get(po10, i64)
	case .Int32:
		return _exact_int_get(po10, i32)
	case .Int16:
		return _exact_int_get(po10, i16)
	case .Int8:
		return _exact_int_get(po10, i8)
	case .UInt128:
		return _exact_int_get(po10, u128)
	case .UInt64:
		return _exact_int_get(po10, u64)
	case .UInt32:
		return _exact_int_get(po10, u32)
	case .UInt16:
		return _exact_int_get(po10, u16)
	case .UInt8:
		return _exact_int_get(po10, u8)
	case .Real64:
		return exact.to_float({po10, 1}, f64)
	case .Real32:
		return exact.to_float({po10, 1}, f32)
	case .Real16:
		return exact.to_float({po10, 1}, f16)
	case:
		fmt.panicf("invalid type for _power_of_ten: %s", type)
	}
}

_exact_int_get :: proc(value: exact.Int, $T: typeid) -> T {
	switch integer in value {
	case i128:
		return T(integer)
	case ^big.Int:
		result, err := big.int_get(integer, T)
		assert(err == nil)
		return result
	}
	unreachable()
}

// binary operators where you convert the result to the target type *after* the operation instead of before
CONVERT_AFTER_BINOPS :: bit_set[common.Binary_Op] {
	.True_Divide,
	.Truncate_Divide,
	.Modulo,
	.Remainder,
}

_lower_binop :: proc(fb: ^Func_Builder, binop: ^hir.Binop_Expr) -> mir.Operand {
	switch binop.op {
	case .Add:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Add{mode = mode, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Subtract:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Sub{mode = mode, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Multiply:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Mul{mode = mode, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .True_Divide:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Div{mode = mode, dest = result, lhs = lhs, rhs = rhs})
		// TODO: half-even rounding for decimal division
		return out

	case .Truncate_Divide:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result := _new_mut_tmp(fb, binop.type)
		_append_ops(fb, mir.Div{mode = mode, dest = result, lhs = lhs, rhs = rhs})

		lhs_type, _, _ := hir.type_and_unit(binop.lhs)
		if analysis.is_binfloat(lhs_type) {
			_append_ops(fb, mir.Truncate{dest = result, type = mode.type, value = result})
		} else if dec_type, ok := lhs_type.(hir.Fixed_Decimal); ok {
			panic("TODO: define and implement // for decimal types")
		}
		return result

	case .Remainder:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Rem{mode = mode, dest = result, lhs = lhs, rhs = rhs})
		// TODO: scale down decimal division and convert to the target machine type
		return out

	case .Modulo:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result := _new_mut_tmp(fb, binop.type)
		_append_ops(fb, mir.Rem{mode = mode, dest = result, lhs = lhs, rhs = rhs})

		before := fb.current_block_id
		negative := _new_block(fb)
		_append_ops(
			fb,
			mir.Add{mode = mode, dest = result, lhs = result, rhs = rhs},
			to_block = negative,
		)
		after := _new_block(fb)

		zero := _materialize_number(fb, exact.RAT_ZERO, binop.type)
		_end_block(
			fb,
			mir.Branch_Less{lhs = result, rhs = zero, lt_branch = negative, ge_branch = after},
			before,
		)
		_end_block(fb, mir.Jump{next = after}, negative)

		// TODO: scale down decimal division and convert to the target machine type
		fb.current_block_id = after
		return result


	case .Bitwise_And:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Bitwise_And{dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Or:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Bitwise_Or{dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Xor:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Bitwise_Xor{dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Shift_Left:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Shift_Left{type = mode.type, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Shift_Right:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Shift_Right{type = mode.type, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Rotate_Left:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Rotate_Left{type = mode.type, dest = result, lhs = lhs, rhs = rhs})
		return out

	case .Bitwise_Rotate_Right:
		lhs, rhs, mode := _lower_binop_operands(fb, binop)
		result, out := _new_tmp(fb, binop.type)
		_append_ops(fb, mir.Rotate_Right{type = mode.type, dest = result, lhs = lhs, rhs = rhs})
		return out


	case .Equal, .Not_Equal, .Less, .Less_Equal, .Greater, .Greater_Equal, .Is, .Is_Not, .And, .Or:
		mat_bool := _new_mut_tmp(fb, hir.Primitive_Type.Boolean)

		true_block := _new_block(fb)
		_append_ops(
			fb,
			mir.Set{dest = mat_bool, value = mir.Constant(true)},
			to_block = true_block,
		)

		false_block := _new_block(fb)
		_append_ops(
			fb,
			mir.Set{dest = mat_bool, value = mir.Constant(false)},
			to_block = false_block,
		)

		_lower_binop_cond(fb, binop, true_block, false_block)
		after := _new_block(fb)

		_end_block(fb, mir.Jump{after}, true_block)
		_end_block(fb, mir.Jump{after}, false_block)

		fb.current_block_id = after
		return mat_bool

	case .Power:
	}
	fmt.panicf("mir lowering not implemented for binop %s", common.BINARY_OP_STRINGS[binop.op])
}

_lower_binop_operands :: proc(
	fb: ^Func_Builder,
	binop: ^hir.Binop_Expr,
) -> (
	lhs, rhs: mir.Operand,
	mode: mir.Arithmetic_Mode,
) {

	lhs_type, _, _ := hir.type_and_unit(binop.lhs)
	rhs_type, _, _ := hir.type_and_unit(binop.rhs)
	lhs = _lower_expression(fb, binop.lhs)
	rhs = _lower_expression(fb, binop.rhs)

	if ldec, rdec, ok := util.extract_pair(lhs_type, rhs_type, hir.Fixed_Decimal); ok {
		lhs_mir_type := lower_type(fb.ctx, lhs_type)
		rhs_mir_type := lower_type(fb.ctx, rhs_type)

		common_dec: hir.Fixed_Decimal
		common_type: mir.Primitive_Type
		#partial switch binop.op {
		case .Equal, .Not_Equal, .Less, .Less_Equal, .Greater, .Greater_Equal:
			common_dec = hir.Fixed_Decimal {
				digits = u8(
					max(int(ldec.digits) - int(ldec.scale), int(rdec.digits) - int(rdec.scale)) +
					int(max(ldec.scale, rdec.scale)),
				),
				scale  = max(ldec.scale, rdec.scale),
			}
			common_type = lower_type(fb.ctx, common_dec).(mir.Primitive_Type)
		case:
			common_dec = binop.type.(hir.Fixed_Decimal)
			common_type = lower_type(fb.ctx, binop.type).(mir.Primitive_Type)
		}
		mode = {
			type     = common_type,
			overflow = .None,
		}

		if binop.op not_in CONVERT_AFTER_BINOPS {
			if lhs_mir_type != common_type {
				ltemp, out := _new_tmp(fb, common_dec)
				_append_ops(fb, mir.Convert{dest = ltemp, value = lhs, type = common_type})
				lhs = out
			}

			if rhs_mir_type != common_type {
				rtemp, out := _new_tmp(fb, common_dec)
				_append_ops(fb, mir.Convert{dest = rtemp, value = rhs, type = common_type})
				rhs = out
			}
		}

		#partial switch binop.op {
		case .Multiply: // do not scale; intentionally blank
		case .True_Divide, .Truncate_Divide:
			// FIXME: the working type here might be too narrow
			scale_delta := rdec.scale + common_dec.scale - ldec.scale
			if scale_delta > 0 {
				ltemp, out := _new_tmp(fb, common_dec)
				_append_ops(
					fb,
					mir.Mul {
						dest = ltemp,
						lhs = lhs,
						rhs = _power_of_ten(scale_delta, common_type),
						mode = mode,
					},
				)
				lhs = out
			} else if scale_delta < 0 {
				rtemp, out := _new_tmp(fb, common_dec)
				_append_ops(
					fb,
					mir.Mul {
						dest = rtemp,
						lhs = rhs,
						rhs = _power_of_ten(-scale_delta, common_type),
						mode = mode,
					},
				)
				rhs = out
			}
		case:
			if ldec.scale < common_dec.scale {
				ltemp, out := _new_tmp(fb, common_dec)
				_append_ops(
					fb,
					mir.Mul {
						dest = ltemp,
						lhs = lhs,
						rhs = _power_of_ten(common_dec.scale - ldec.scale, common_type),
						mode = mode,
					},
				)
				lhs = out
			}

			if rdec.scale < common_dec.scale {
				rtemp, out := _new_tmp(fb, common_dec)
				_append_ops(
					fb,
					mir.Mul {
						dest = rtemp,
						lhs = rhs,
						rhs = _power_of_ten(common_dec.scale - rdec.scale, common_type),
						mode = mode,
					},
				)
				rhs = out
			}
		}
	} else {
		type, _, ok := hir.type_and_unit(binop.lhs)
		assert(ok)
		underlying := analysis.underlying_type(type)
		lowered_type := lower_type(fb.ctx, underlying)
		if mir_primitive, mprim_ok := lowered_type.(mir.Primitive_Type); mprim_ok {
			mode.type = mir_primitive
			if hir_primitive, hprim_ok := underlying.(hir.Primitive_Type);
			   hprim_ok && hir_primitive == .Int {
				mode.overflow = .Panic
			} else if analysis.is_integer(type) {
				mode.overflow = .Wrap
			}
		}
	}

	return lhs, rhs, mode
}

_arithmetic_mode :: proc(fb: ^Func_Builder, input: hir.Expression) -> mir.Arithmetic_Mode {
	type, _, ok := hir.type_and_unit(input)
	assert(ok)
	underlying := analysis.underlying_type(type)
	primitive := lower_type(fb.ctx, underlying).(mir.Primitive_Type)
	overflow: mir.Overflow_Mode = .None
	if hir_primitive, primitive_ok := underlying.(hir.Primitive_Type);
	   primitive_ok && hir_primitive == .Int {
		overflow = .Panic
	} else if analysis.is_integer(type) {
		overflow = .Wrap
	}
	return {type = primitive, overflow = overflow}
}

_lower_condition :: proc(
	fb: ^Func_Builder,
	cond: hir.Expression,
	true_block, false_block: mir.Block_ID,
) {
	#partial switch node in cond {
	case ^hir.Binop_Expr:
		if _lower_binop_cond(fb, node, true_block, false_block) {
			return
		}
	}

	value := _lower_expression(fb, cond)

	type, _, cond_ok := hir.type_and_unit(cond)

	#partial switch t in type {
	case hir.Primitive_Type:
		assert(t == .Boolean, "tried to lower condition of non-boolean expression")
		_end_block(
			fb,
			mir.Branch_Zero{value = value, z_branch = false_block, nz_branch = true_block},
		)
	case ^hir.Pointer_Type:
		assert(t.ownership == .Weak, "tried to lower condition of non-weak pointer")
		_end_block(
			fb,
			mir.Weak_Ptr_Valid {
				value = value,
				valid_branch = true_block,
				invalid_branch = false_block,
			},
		)
	case ^hir.Optional_Type:
		_end_block(
			fb,
			mir.Branch_Zero{value = value, z_branch = false_block, nz_branch = true_block},
		)
	case:
		fmt.panicf("cannot lower condition of type %s", type)
	}
}

_lower_binop_cond :: proc(
	fb: ^Func_Builder,
	cond: ^hir.Binop_Expr,
	true_block, false_block: mir.Block_ID,
) -> bool {

	#partial switch cond.op {
	case .Equal:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			eq := lower_as_runtime_call(fb, "string_eq", lhs, rhs)
			_end_block(
				fb,
				mir.Branch_Zero{value = eq, nz_branch = true_block, z_branch = false_block},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Equal {
					lhs = lhs,
					rhs = rhs,
					eq_branch = true_block,
					ne_branch = false_block,
				},
			)
		}
	case .Not_Equal:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			eq := lower_as_runtime_call(fb, "string_eq", lhs, rhs)
			_end_block(
				fb,
				mir.Branch_Zero{value = eq, z_branch = true_block, nz_branch = false_block},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Equal {
					lhs = lhs,
					rhs = rhs,
					eq_branch = false_block,
					ne_branch = true_block,
				},
			)
		}
	case .Less:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			cmp := lower_as_runtime_call(fb, "string_cmp", lhs, rhs)
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = cmp,
					rhs = mir.Constant(i64(0)),
					lt_branch = true_block,
					ge_branch = false_block,
				},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = lhs,
					rhs = rhs,
					lt_branch = true_block,
					ge_branch = false_block,
				},
			)
		}
	case .Less_Equal:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			cmp := lower_as_runtime_call(fb, "string_cmp", rhs, lhs)
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = cmp,
					rhs = mir.Constant(i64(0)),
					lt_branch = false_block,
					ge_branch = true_block,
				},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = rhs,
					rhs = lhs,
					lt_branch = false_block,
					ge_branch = true_block,
				},
			)
		}
	case .Greater:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			cmp := lower_as_runtime_call(fb, "string_cmp", rhs, lhs)
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = cmp,
					rhs = mir.Constant(i64(0)),
					lt_branch = true_block,
					ge_branch = false_block,
				},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = rhs,
					rhs = lhs,
					lt_branch = true_block,
					ge_branch = false_block,
				},
			)
		}
	case .Greater_Equal:
		lhs, rhs, _ := _lower_binop_operands(fb, cond)
		type, _, ok := hir.type_and_unit(cond.lhs)
		assert(ok)
		if analysis.is_string(type) {
			cmp := lower_as_runtime_call(fb, "string_cmp", lhs, rhs)
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = cmp,
					rhs = mir.Constant(i64(0)),
					lt_branch = false_block,
					ge_branch = true_block,
				},
			)
		} else {
			_end_block(
				fb,
				mir.Branch_Less {
					lhs = lhs,
					rhs = rhs,
					lt_branch = false_block,
					ge_branch = true_block,
				},
			)
		}
	case .Is:
		panic("TODO: is")
	case .Is_Not:
		panic("TODO: is_not")
	case .And:
		before := fb.current_block_id
		next_cond := _new_block(fb)

		fb.current_block_id = before
		_lower_condition(fb, cond.lhs, next_cond, false_block)

		fb.current_block_id = next_cond
		_lower_condition(fb, cond.rhs, true_block, false_block)
	case .Or:
		before := fb.current_block_id
		next_cond := _new_block(fb)

		fb.current_block_id = before
		_lower_condition(fb, cond.lhs, true_block, next_cond)

		fb.current_block_id = next_cond
		_lower_condition(fb, cond.rhs, true_block, false_block)
	case:
		return false
	}

	return true
}
