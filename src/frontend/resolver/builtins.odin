package resolver

import "core:fmt"


Builtin :: struct {
	id:        Builtin_ID,
	name:      Identifier,
	kind:      Builtin_Kind,
	namespace: Builtin_Namespace,
}

Builtin_ID :: enum {
	// prelude types
	Int = 1,
	Int128,
	Int64,
	Int32,
	Int16,
	Int8,
	UInt128,
	UInt64,
	UInt32,
	UInt16,
	UInt8,
	Decimal,
	Real64,
	Real32,
	Real16,
	Boolean,
	String,
	Rune,
	Byte,
	AnyDecimal,
	TypeID,
	Any,
	// annotations
	Anno_Doc,
	Anno_Backing,
	Anno_Deprecated,
	Anno_Pure,
	Anno_Layout,
	Anno_Diverges,
	// functions
	Type_Size, // the size of any given type, or a value's type
	New,
	Make,
	Clone,
	Deep_Clone,
	Abs, // produces an expression that turns negative values positive
	Min, // produces an expression that selects the smallest argument
	Max, // produces an expression that selects the largest argument
	Len, // length of a string or 1d array
	Cap, // dynamic array capacity
	Shape, // shape of any array, expressed as a fixed array
	Count, // total number of indexable elements of any collection
	// bits
	Bit_And,
	Bit_Or,
	Bit_Xor,
	Bit_Complement,
	Bit_Sub, // same as bits.and(lhs, bits.compl(rhs))
	Bit_Shift_Left,
	Bit_Rotate_Left,
	Bit_Shift_Right,
	Bit_Rotate_Right,
	Bit_Mask, // COMPTIME: synthesizes a flexible unsigned integer with bits in an exclusive range set
	Bit_Cast, // a safer version of transmute that only works on primitives and fixed arrays
	Bit_Count_Ones,
	Bit_Count_Zeros,
	Bit_Count_Leading_Zeros,
	Bit_Count_Trailing_Zeros,
	Bit_Reverse,
	// unsafe
	RawPtr,
	Pointer,
	PtrAdd,
	PtrCast,
	DataPtr,
	Transmute,
}

Builtin_Kind :: enum {
	Primitive_Type,
	Parametric_Type,
	Variable,
	Callable,
	Annotation,
}

Builtin_Namespace :: enum {
	Prelude = 0,
	Unsafe,
	Floats,
	Bits,
	Atomic,
	SIMD,
	CTTI,
	RTTI,
}
NOT_A_BUILTIN :: Builtin_Namespace(-1)

BUILTIN_NAMESPACE_PACKAGES := [Builtin_Namespace]struct {
	path: string,
	name: Identifier,
} {
	.Prelude = {"builtins", "builtins"},
	.Unsafe  = {"unsafe", "unsafe"},
	.Floats  = {"floats", "floats"},
	.Bits    = {"bits", "bits"},
	.Atomic  = {"atomic", "atomic"},
	.SIMD    = {"simd", "simd"},
	.CTTI    = {"ctti", "ctti"},
	.RTTI    = {"rtti", "rtti"},
}

// Builtin symbol IDs are assigned from declaration order by initialize. This
// keeps them deterministic without requiring each builtin to maintain its own
// ID, and makes adding a builtin unable to collide with an existing ID.
BUILTINS := [Builtin_ID]Builtin {
	// = <prelude> =
	// Core Types
	.Int = {name = "Int", kind = .Primitive_Type},
	.Int128 = {name = "Int128", kind = .Primitive_Type},
	.Int64 = {name = "Int64", kind = .Primitive_Type},
	.Int32 = {name = "Int32", kind = .Primitive_Type},
	.Int16 = {name = "Int16", kind = .Primitive_Type},
	.Int8 = {name = "Int8", kind = .Primitive_Type},
	.UInt128 = {name = "UInt128", kind = .Primitive_Type},
	.UInt64 = {name = "UInt64", kind = .Primitive_Type},
	.UInt32 = {name = "UInt32", kind = .Primitive_Type},
	.UInt16 = {name = "UInt16", kind = .Primitive_Type},
	.UInt8 = {name = "UInt8", kind = .Primitive_Type},
	.Decimal = {name = "Decimal", kind = .Parametric_Type},
	.Real64 = {name = "Real64", kind = .Primitive_Type},
	.Real32 = {name = "Real32", kind = .Primitive_Type},
	.Real16 = {name = "Real16", kind = .Primitive_Type},
	.Boolean = {name = "Boolean", kind = .Primitive_Type},
	.String = {name = "String", kind = .Primitive_Type},
	.Rune = {name = "Rune", kind = .Primitive_Type},
	.Byte = {name = "Byte", kind = .Primitive_Type},
	.AnyDecimal = {name = "AnyDecimal", kind = .Primitive_Type}, // prob will go in RTTI eventually...
	.TypeID = {name = "TypeID", kind = .Primitive_Type, namespace = .RTTI},
	.Any = {name = "Any", kind = .Primitive_Type, namespace = .RTTI},

	// Annotations
	.Anno_Doc = {name = "doc", kind = .Annotation},
	.Anno_Backing = {name = "backing", kind = .Annotation},
	.Anno_Deprecated = {name = "deprecated", kind = .Annotation},
	.Anno_Pure = {name = "pure", kind = .Annotation},
	.Anno_Layout = {name = "layout", kind = .Annotation},
	.Anno_Diverges = {name = "diverges", kind = .Annotation},

	// Functions
	.Type_Size = {name = "sizeof", kind = .Callable},
	.New = {name = "new", kind = .Callable},
	.Make = {name = "make", kind = .Callable},
	.Clone = {name = "clone", kind = .Callable},
	.Deep_Clone = {name = "deep_clone", kind = .Callable},
	.Abs = {name = "abs", kind = .Callable},
	.Min = {name = "min", kind = .Callable},
	.Max = {name = "max", kind = .Callable},
	.Len = {name = "len", kind = .Callable},
	.Cap = {name = "cap", kind = .Callable},
	.Shape = {name = "shape", kind = .Callable},
	.Count = {name = "count", kind = .Callable},

	// = core::unsafe =
	.RawPtr = {namespace = .Unsafe, name = "RawPtr", kind = .Primitive_Type},
	.Pointer = {namespace = .Unsafe, name = "Pointer", kind = .Parametric_Type},
	.PtrAdd = {namespace = .Unsafe, name = "ptr_add", kind = .Callable},
	.PtrCast = {namespace = .Unsafe, name = "ptr_cast", kind = .Callable},
	.DataPtr = {namespace = .Unsafe, name = "data_ptr", kind = .Callable},
	.Transmute = {namespace = .Unsafe, name = "transmute", kind = .Callable},

	// = core::bits =
	.Bit_And = {namespace = .Bits, name = "and", kind = .Callable},
	.Bit_Or = {namespace = .Bits, name = "or", kind = .Callable},
	.Bit_Xor = {namespace = .Bits, name = "xor", kind = .Callable},
	.Bit_Complement = {namespace = .Bits, name = "not", kind = .Callable},
	.Bit_Sub = {namespace = .Bits, name = "sub", kind = .Callable},
	.Bit_Shift_Left = {namespace = .Bits, name = "shl", kind = .Callable},
	.Bit_Rotate_Left = {namespace = .Bits, name = "rotl", kind = .Callable},
	.Bit_Shift_Right = {namespace = .Bits, name = "shr", kind = .Callable},
	.Bit_Rotate_Right = {namespace = .Bits, name = "rotr", kind = .Callable},
	.Bit_Mask = {namespace = .Bits, name = "mask", kind = .Callable},
	.Bit_Cast = {namespace = .Bits, name = "cast", kind = .Callable},
	.Bit_Count_Ones = {namespace = .Bits, name = "count_ones", kind = .Callable},
	.Bit_Count_Zeros = {namespace = .Bits, name = "count_zeros", kind = .Callable},
	.Bit_Count_Leading_Zeros = {namespace = .Bits, name = "count_leading_zeros", kind = .Callable},
	.Bit_Count_Trailing_Zeros = {
		namespace = .Bits,
		name = "count_trailing_zeros",
		kind = .Callable,
	},
	.Bit_Reverse = {namespace = .Bits, name = "reverse", kind = .Callable},
}
@(rodata)
BUILTIN_ALIASES := [?]struct {
	namespace: Builtin_Namespace,
	name:      Identifier,
	to:        Builtin_ID,
} {
	{.Bits, "a", .Bit_And},
	{.Bits, "mul", .Bit_And},
	{.Bits, "o", .Bit_Or},
	{.Bits, "add", .Bit_Or},
	{.Bits, "x", .Bit_Xor},
	{.Bits, "compl", .Bit_Complement},
	{.Bits, "shift_left", .Bit_Shift_Left},
	{.Bits, "shift_right", .Bit_Shift_Right},
	{.Bits, "rotate_left", .Bit_Rotate_Left},
	{.Bits, "rotate_right", .Bit_Rotate_Right},
	{.Bits, "rol", .Bit_Rotate_Left},
	{.Bits, "ror", .Bit_Rotate_Right},
	{.Bits, "popcount", .Bit_Count_Ones},
	{.Bits, "popcnt", .Bit_Count_Ones},
	{.Bits, "clz", .Bit_Count_Leading_Zeros},
}

_builtins: [Builtin_Namespace]map[Identifier]^Builtin

initialize :: proc() {
	for &b in _builtins {
		b = make(map[Identifier]^Builtin)
	}

	for &builtin, id in BUILTINS {
		builtin.id = id

		fmt.assertf(
			builtin.name not_in _builtins[builtin.namespace],
			"duplicate %s builtin name %q",
			builtin.namespace,
			builtin.name,
		)
		_builtins[builtin.namespace][builtin.name] = &builtin
	}

	for alias in BUILTIN_ALIASES {
		fmt.assertf(
			alias.name not_in _builtins[alias.namespace],
			"duplicate %s builtin alias name %q",
			alias.namespace,
			alias.name,
		)
		_builtins[alias.namespace][alias.name] = &BUILTINS[alias.to]
	}
}

builtin_lookup :: proc(name: Identifier) -> Symbol {
	if builtin, ok := _builtins[.Prelude][name]; ok {
		return builtin
	}
	return nil
}
