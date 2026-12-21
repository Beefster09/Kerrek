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

Unary_Op :: enum {
	Positive = 1,
	Negate,
	Not,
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

@(rodata)
UNARY_OP_STRINGS := [Unary_Op]string {
	.Positive = "+",
	.Negate   = "-",
	.Not      = "not",
}

@(rodata)
BINARY_OP_STRINGS := [Binary_Op]string {
	.Add             = "+",
	.Subtract        = "-",
	.Multiply        = "*",
	.True_Divide     = "/",
	.Truncate_Divide = "//",
	.Remainder       = "%",
	.Modulo          = "mod",
	.Power           = "**",
	.Equal           = "==",
	.Not_Equal       = "!=",
	.Less            = "<",
	.Less_Equal      = "<=",
	.Greater         = ">",
	.Greater_Equal   = ">=",
	.Is              = "is",
	.Is_Not          = "is_not",
	.And             = "and",
	.Or              = "or",
}
