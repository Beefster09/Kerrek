#+test
package analysis

import "core:testing"

import "../hir"

@(test)
test_type_predicate_overloads :: proc(t: ^testing.T) {
	integer := hir.Type(hir.Primitive_Type.Int)
	decimal := hir.Type(hir.Fixed_Decimal{digits = 5, scale = 2})
	distinct_type := hir.Distinct_Type{underlying = integer}
	tagged := hir.Tagged_Type{base = &distinct_type}
	pointer := hir.Pointer_Type{to = integer, ownership = .Owned}
	wrapped_pointer := hir.Distinct_Type{underlying = &pointer}

	cases := [?]struct {
		type: hir.Type,
		numeric, integer, decimal, pointer, zeroable, nilable: bool,
	} {
		{integer, true, true, false, false, true, false},
		{decimal, true, false, true, false, true, false},
		{&tagged, true, true, false, false, true, false},
		{&wrapped_pointer, false, false, false, true, false, false},
		{hir.Primitive_Type.RawPtr, false, false, false, true, true, true},
		{hir.Primitive_Type.TypeID, false, false, false, false, false, false},
	}
	for tc in cases {
		comptime_type := Comptime_Type(tc.type)
		testing.expect(t, is_numeric(tc.type) == tc.numeric)
		testing.expect(t, is_numeric(comptime_type) == tc.numeric)
		testing.expect(t, is_integer(tc.type) == tc.integer)
		testing.expect(t, is_integer(comptime_type) == tc.integer)
		testing.expect(t, is_decimal(tc.type) == tc.decimal)
		testing.expect(t, is_decimal(comptime_type) == tc.decimal)
		testing.expect(t, is_pointer(tc.type) == tc.pointer)
		testing.expect(t, is_pointer(comptime_type) == tc.pointer)
		testing.expect(t, is_zeroable(tc.type) == tc.zeroable)
		testing.expect(t, is_zeroable(comptime_type) == tc.zeroable)
		testing.expect(t, is_nilable(tc.type) == tc.nilable)
		testing.expect(t, is_nilable(comptime_type) == tc.nilable)
	}

	flexible := Comptime_Type(Flexible_Type{affinity = .Rational})
	testing.expect(t, is_numeric(flexible))
	testing.expect(t, is_signed(flexible))
	testing.expect(t, !is_integer(flexible))
	testing.expect(t, !is_pointer(flexible))
}
