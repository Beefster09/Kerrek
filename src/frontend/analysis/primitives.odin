package analysis

import "../hir"
import "../resolver"

@(rodata)
PRIMITIVE_TYPE_METADATA := [hir.Primitive_Type]struct #all_or_none {
	implicitly_to:    bit_set[hir.Primitive_Type],
	explicit_group:   Explicit_Conversion_Group,
	// The number of bits the type takes up
	// -1 for "considered an implementation detail / system-dependent"
	size_bytes:       int,
	// The number of bits of absolute precision
	// -1 for unknown/not applicable
	significant_bits: int,
	// The number of base-10 significant digits representable without loss
	// -1 for unknown/not applicable
	decimal_digits:   int,
	signedness:       enum u8 {
		Not_Applicable,
		Unknown,
		Unsigned,
		Signed,
	},
	numeric_class:    enum u8 {
		Not_A_Number,
		Unknown,
		Float,
		Integer,
		Decimal,
	},
} {
	.Int = {
		implicitly_to = {.Any},
		explicit_group = .Numeric,
		size_bytes = 8,
		significant_bits = 63,
		decimal_digits = 18,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.Int128 = {
		implicitly_to = {.Any, .Int128},
		explicit_group = .Numeric,
		size_bytes = 16,
		significant_bits = 127,
		decimal_digits = 38,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.Int64 = {
		implicitly_to = {.Any, .Int64, .Int128},
		explicit_group = .Numeric,
		size_bytes = 8,
		significant_bits = 63,
		decimal_digits = 18,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.Int32 = {
		implicitly_to = {.Any, .Int32, .Int64, .Int128, .Real64},
		explicit_group = .Numeric,
		size_bytes = 4,
		significant_bits = 31,
		decimal_digits = 9,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.Int16 = {
		implicitly_to = {.Any, .Int16, .Int32, .Int64, .Int128, .Real32, .Real64},
		explicit_group = .Numeric,
		size_bytes = 2,
		significant_bits = 15,
		decimal_digits = 4,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.Int8 = {
		implicitly_to = {.Any, .Int8, .Int16, .Int32, .Int64, .Int128, .Real16, .Real32, .Real64},
		explicit_group = .Numeric,
		size_bytes = 1,
		significant_bits = 7,
		decimal_digits = 2,
		signedness = .Signed,
		numeric_class = .Integer,
	},
	.UInt128 = {
		implicitly_to = {.Any, .UInt128},
		explicit_group = .Numeric,
		size_bytes = 16,
		significant_bits = 128,
		decimal_digits = 38,
		signedness = .Unsigned,
		numeric_class = .Integer,
	},
	.UInt64 = {
		implicitly_to = {.Any, .UInt64, .UInt128, .Int128},
		explicit_group = .Numeric,
		size_bytes = 8,
		significant_bits = 64,
		decimal_digits = 19,
		signedness = .Unsigned,
		numeric_class = .Integer,
	},
	.UInt32 = {
		implicitly_to = {.Any, .UInt32, .UInt64, .UInt128, .Int64, .Int128, .Real64},
		explicit_group = .Numeric,
		size_bytes = 4,
		significant_bits = 32,
		decimal_digits = 9,
		signedness = .Unsigned,
		numeric_class = .Integer,
	},
	.UInt16 = {
		implicitly_to = {
			.Any,
			.UInt16,
			.UInt32,
			.UInt64,
			.UInt128,
			.Int32,
			.Int64,
			.Int128,
			.Real32,
			.Real64,
		},
		explicit_group = .Numeric,
		size_bytes = 2,
		significant_bits = 16,
		decimal_digits = 4,
		signedness = .Unsigned,
		numeric_class = .Integer,
	},
	.UInt8 = {
		implicitly_to = {
			.Any,
			.UInt8,
			.UInt16,
			.UInt32,
			.UInt64,
			.UInt128,
			.Int16,
			.Int32,
			.Int64,
			.Int128,
			.Real16,
			.Real32,
			.Real64,
		},
		explicit_group = .Numeric,
		size_bytes = 1,
		significant_bits = 8,
		decimal_digits = 2,
		signedness = .Unsigned,
		numeric_class = .Integer,
	},
	.Real64 = {
		implicitly_to = {.Any, .Real64},
		explicit_group = .Numeric,
		size_bytes = 8,
		significant_bits = 53,
		decimal_digits = 15,
		signedness = .Signed,
		numeric_class = .Float,
	},
	.Real32 = {
		implicitly_to = {.Any, .Real32, .Real64},
		explicit_group = .Numeric,
		size_bytes = 4,
		significant_bits = 24,
		decimal_digits = 6,
		signedness = .Signed,
		numeric_class = .Float,
	},
	.Real16 = {
		implicitly_to = {.Any, .Real16, .Real32, .Real64},
		explicit_group = .Numeric,
		size_bytes = 2,
		significant_bits = 11,
		decimal_digits = 3,
		signedness = .Signed,
		numeric_class = .Float,
	},
	.Boolean = {
		implicitly_to = {.Any, .Boolean},
		explicit_group = .Boolean,
		size_bytes = 1,
		significant_bits = 1,
		decimal_digits = 0,
		signedness = .Unsigned,
		numeric_class = .Not_A_Number,
	},
	.String = {
		implicitly_to = {.Any, .String},
		explicit_group = .String,
		size_bytes = -1,
		significant_bits = -1,
		decimal_digits = -1,
		signedness = .Not_Applicable,
		numeric_class = .Not_A_Number,
	},
	.Rune = {
		implicitly_to = {.Any, .Rune},
		explicit_group = .Numeric,
		size_bytes = 4,
		significant_bits = 21,
		decimal_digits = 6,
		signedness = .Unsigned,
		numeric_class = .Not_A_Number,
	},
	.Byte = {
		implicitly_to = {.Any, .Byte},
		explicit_group = .Numeric,
		size_bytes = 1,
		significant_bits = 8,
		decimal_digits = 2,
		signedness = .Unsigned,
		numeric_class = .Not_A_Number,
	},
	.TypeID = {
		implicitly_to = {.Any, .TypeID},
		explicit_group = .Unconvertible,
		size_bytes = -1,
		significant_bits = -1,
		decimal_digits = -1,
		signedness = .Not_Applicable,
		numeric_class = .Not_A_Number,
	},
	.AnyDecimal = {
		implicitly_to = {.Any, .AnyDecimal},
		explicit_group = .Unconvertible,
		size_bytes = -1,
		significant_bits = -1,
		decimal_digits = -1,
		signedness = .Signed,
		numeric_class = .Decimal,
	},
	.Any = {
		implicitly_to = {.Any},
		explicit_group = .Unconvertible,
		size_bytes = -1,
		significant_bits = -1,
		decimal_digits = -1,
		signedness = .Unknown,
		numeric_class = .Unknown,
	},
	.RawPtr = {
		implicitly_to = {.RawPtr, .Any},
		explicit_group = .Pointers,
		size_bytes = 8,
		significant_bits = -1,
		decimal_digits = -1,
		signedness = .Not_Applicable,
		numeric_class = .Not_A_Number,
	},
}

/* the actual sizes of the primitive types
 * The main metadata table has some -1 sizes to indicate they could potentially
 * be implementation-dependent at some point in the future
 */
@(rodata)
PRIMITIVE_SIZES := [hir.Primitive_Type]int {
	.Int        = 8,
	.Int128     = 16,
	.Int64      = 8,
	.Int32      = 4,
	.Int16      = 2,
	.Int8       = 1,
	.UInt128    = 16,
	.UInt64     = 8,
	.UInt32     = 4,
	.UInt16     = 2,
	.UInt8      = 1,
	.Real64     = 8,
	.Real32     = 4,
	.Real16     = 2,
	.Boolean    = 1,
	.String     = 16,
	.Rune       = 4,
	.Byte       = 1,
	.TypeID     = 8,
	.AnyDecimal = 24, // FIXME? might possibly be 32, depending on padding/alignment
	.Any        = 16, // internally is RawPtr + TypeID
	.RawPtr     = 8,
}


Explicit_Conversion_Group :: enum {
	Unconvertible,
	Numeric,
	String,
	Boolean,
	Pointers,
}


_primitive_type_from_builtin :: proc(builtin: ^resolver.Builtin) -> (hir.Primitive_Type, bool) {
	#partial switch builtin.id {
	case .Int:
		return .Int, true
	case .Int128:
		return .Int128, true
	case .Int64:
		return .Int64, true
	case .Int32:
		return .Int32, true
	case .Int16:
		return .Int16, true
	case .Int8:
		return .Int8, true
	case .UInt128:
		return .UInt128, true
	case .UInt64:
		return .UInt64, true
	case .UInt32:
		return .UInt32, true
	case .UInt16:
		return .UInt16, true
	case .UInt8:
		return .UInt8, true
	case .Real64:
		return .Real64, true
	case .Real32:
		return .Real32, true
	case .Real16:
		return .Real16, true
	case .Boolean:
		return .Boolean, true
	case .String:
		return .String, true
	case .Rune:
		return .Rune, true
	case .Byte:
		return .Byte, true
	case .RawPtr:
		return .RawPtr, true
	case .Any:
		return .Any, true
	case .AnyDecimal:
		return .AnyDecimal, true
	case .TypeID:
		return .TypeID, true
	}

	return {}, false
}


_primitive_is_numeric :: proc(prim: hir.Primitive_Type) -> bool {
	num_class := PRIMITIVE_TYPE_METADATA[prim].numeric_class
	return num_class == .Integer || num_class == .Decimal || num_class == .Float
}
