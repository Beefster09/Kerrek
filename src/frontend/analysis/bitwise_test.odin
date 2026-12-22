package analysis

import "core:testing"
import "core:mem"

import "../../common"
import "../../common/exact"
import "../hir"

@(test)
comptime_bitwise :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&arena)

	cases := [?]struct {
		op:       common.Binary_Op,
		lhs, rhs: i128,
		type:     Comptime_Type,
		expected: i128,
	} {
		{.Bitwise_And, -1, 0xA5, nil, 0xA5},
		{.Bitwise_Or, -16, 3, nil, -13},
		{.Bitwise_Xor, -1, 0xA5, nil, -166},
		{.Bitwise_Shift_Left, 0x81, 1, hir.Type(hir.Primitive_Type.UInt8), 2},
		{.Bitwise_Shift_Left, 1, 8, hir.Type(hir.Primitive_Type.UInt8), 0},
		{.Bitwise_Shift_Right, -5, 1, hir.Type(hir.Primitive_Type.Int8), -3},
		{.Bitwise_Shift_Right, -5, 200, hir.Type(hir.Primitive_Type.Int8), -1},
		{.Bitwise_Rotate_Left, 0x81, 9, hir.Type(hir.Primitive_Type.UInt8), 3},
		{.Bitwise_Rotate_Right, 1, 1, hir.Type(hir.Primitive_Type.UInt8), 128},
		{.Bitwise_Rotate_Left, 64, 1, hir.Type(hir.Primitive_Type.Int8), -128},
		{.Bitwise_Rotate_Right, -128, 8, hir.Type(hir.Primitive_Type.Int8), -128},
	}
	for tc in cases {
		actual := _comptime_binop(tc.op, exact.Rat{tc.lhs, 1}, exact.Rat{tc.rhs, 1}, context.temp_allocator, tc.type).(exact.Rat)
		testing.expect(t, exact.eq(actual, exact.Rat{tc.expected, 1}, context.temp_allocator))
	}

	wide := exact.Rat{exact.int_shl(1, 200, context.temp_allocator), 1}
	actual := _comptime_binop(.Bitwise_Xor, wide, exact.Rat{-1, 1}, context.temp_allocator).(exact.Rat)
	expected := exact.sub(exact.negate(wide, context.temp_allocator), exact.RAT_ONE, context.temp_allocator)
	testing.expect(t, exact.eq(actual, expected, context.temp_allocator))
	shifted := _comptime_binop(.Bitwise_Shift_Right, exact.negate(wide, context.temp_allocator), exact.Rat{150, 1}, context.temp_allocator).(exact.Rat)
	testing.expect(t, exact.eq(shifted, exact.negate(exact.Rat{exact.int_shl(1, 50, context.temp_allocator), 1}, context.temp_allocator), context.temp_allocator))
	negative_odd := exact.sub(exact.negate(wide, context.temp_allocator), exact.RAT_ONE, context.temp_allocator)
	shifted_odd := _comptime_binop(.Bitwise_Shift_Right, negative_odd, exact.Rat{150, 1}, context.temp_allocator).(exact.Rat)
	expected_odd := exact.sub(shifted, exact.RAT_ONE, context.temp_allocator)
	testing.expect(t, exact.eq(shifted_odd, expected_odd, context.temp_allocator))

	complement := _comptime_unop(.Bitwise_Complement, exact.Rat{0x55, 1}, context.temp_allocator, hir.Type(hir.Primitive_Type.UInt8)).(exact.Rat)
	testing.expect(t, exact.eq(complement, exact.Rat{0xAA, 1}, context.temp_allocator))
}
