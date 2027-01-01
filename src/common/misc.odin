package common

import "base:intrinsics"
import "base:runtime"
import "core:io"
import "core:math/big"
import "core:strings"

import "exact"

Primitive_Value :: union #no_nil {
	Untyped_Nil,
	Untyped_Zero,
	exact.Rat,
	string,
	rune,
	byte,
	bool,
}

Untyped_Nil :: struct {}
Untyped_Zero :: struct {}

INT64_DECIMAL_MAX_MAGNITUDE :: 18.964889726830815
INT128_DECIMAL_MAX_MAGNITUDE :: 38.23080944932561

Pointer_Ownership :: enum {
	Borrow,
	Owned,
	Shared,
	Weak,
	Unsafe,
}

Loop_Condition_Position :: enum {
	Unconditional,
	Before,
	After,
}

Parameter_Flags :: bit_set[Parameter_Flag]
Parameter_Flag :: enum {
	Named_Only,
	Variadic,
	Comptime,
}

Unary_Op :: enum {
	Positive = 1,
	Negate,
	Not,
	Bitwise_Complement,
}

Binary_Op :: enum {
	Add = 1,
	Subtract,
	Multiply,
	True_Divide,
	Truncate_Divide,
	Remainder,
	Modulo,
	Power,
	Equal,
	Not_Equal,
	Less,
	Less_Equal,
	Greater,
	Greater_Equal,
	Is,
	Is_Not,
	And,
	Or,
	// the following operators exist via intrinsics but not normal grammar
	Bitwise_And,
	Bitwise_Or,
	Bitwise_Xor,
	Bitwise_Shift_Left,
	Bitwise_Rotate_Left,
	Bitwise_Shift_Right,
	Bitwise_Rotate_Right,
}

ARITHMETIC_UNOPS :: bit_set[Unary_Op]{.Positive, .Negate}
ARITHMETIC_BINOPS :: bit_set[Binary_Op] {
	.Add,
	.Subtract,
	.Multiply,
	.True_Divide,
	.Truncate_Divide,
	.Power,
	.Modulo,
	.Remainder,
}

COMPARISON_BINOPS :: bit_set[Binary_Op] {
	.Equal,
	.Not_Equal,
	.Less,
	.Less_Equal,
	.Greater,
	.Greater_Equal,
	.Is,
	.Is_Not,
}

BOOLEAN_UNOPS :: bit_set[Unary_Op]{.Not}
BOOLEAN_BINOPS :: bit_set[Binary_Op]{.And, .Or}

BITWISE_UNOPS :: bit_set[Binary_Op]{.And, .Or}
BITWISE_BINOPS :: bit_set[Binary_Op]{.And, .Or}

@(rodata)
UNARY_OP_STRINGS := [Unary_Op]string {
	.Positive           = "+",
	.Negate             = "-",
	.Not                = "not",
	.Bitwise_Complement = "⟪bitwise complement⟫",
}

@(rodata)
BINARY_OP_STRINGS := [Binary_Op]string {
	.Add                  = "+",
	.Subtract             = "-",
	.Multiply             = "*",
	.True_Divide          = "/",
	.Truncate_Divide      = "//",
	.Remainder            = "%",
	.Modulo               = "mod",
	.Power                = "**",
	.Equal                = "==",
	.Not_Equal            = "!=",
	.Less                 = "<",
	.Less_Equal           = "<=",
	.Greater              = ">",
	.Greater_Equal        = ">=",
	.Is                   = "is",
	.Is_Not               = "is_not",
	.And                  = "and",
	.Or                   = "or",
	.Bitwise_And          = "⟪bitwise and⟫",
	.Bitwise_Or           = "⟪bitwise or⟫",
	.Bitwise_Xor          = "⟪bitwise xor⟫",
	.Bitwise_Shift_Left   = "⟪bitwise shift left⟫",
	.Bitwise_Rotate_Left  = "⟪bitwise rotate left⟫",
	.Bitwise_Shift_Right  = "⟪bitwise shift right⟫",
	.Bitwise_Rotate_Right = "⟪bitwise rotate right⟫",
}
