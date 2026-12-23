package mir

import "../../common"

Instruction :: union {
	Set,
	Clear,
	Convert,
	Get_Addr,
	Add,
	Sub,
	Mul,
	Div,
	Rem,
	Negate,
	Logical_Not,
	Bitwise_Complement,
	Bitwise_And,
	Bitwise_Or,
	Bitwise_Xor,
	Shift_Left,
	Shift_Right,
	Rotate_Left,
	Rotate_Right,
	Truncate,
	Call,
	Indirect_Call,
	Intrinsic,
	Debug_Marker,
}

Set :: struct {
	dest:  Writable,
	value: Operand,
}

Clear :: struct {
	dest: Writable,
}

Convert :: struct {
	dest:  Writable,
	value: Operand,
	type:  Type,
	style: enum {
		Semantic,
		Transmute,
	},
}

Get_Addr :: struct {
	dest: Writable,
	of:   Operand,
}

Arithmetic_Mode :: struct {
	type:     Primitive_Type,
	overflow: Overflow_Mode,
}

Overflow_Mode :: enum u8 {
	None,
	Wrap,
	Panic,
	Saturate,
	Checked,
}

Add :: struct {
	mode: Arithmetic_Mode,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Sub :: struct {
	mode: Arithmetic_Mode,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Mul :: struct {
	mode: Arithmetic_Mode,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Div :: struct {
	mode: Arithmetic_Mode,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Rem :: struct {
	mode: Arithmetic_Mode,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}

Negate :: struct {
	mode:  Arithmetic_Mode,
	dest:  Writable,
	value: Operand,
}
Logical_Not :: struct {
	dest:  Writable,
	value: Operand,
}

Bitwise_Complement :: struct {
	dest:  Writable,
	value: Operand,
}

Bitwise_And :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Bitwise_Or :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Bitwise_Xor :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Shift_Left :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Shift_Right :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Rotate_Left :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}
Rotate_Right :: struct {
	type: Primitive_Type,
	dest: Writable,
	lhs:  Operand,
	rhs:  Operand,
}

Truncate :: struct {
	type:  Primitive_Type,
	dest:  Writable,
	value: Operand,
}

Call :: struct {
	dest: Writable,
	func: union {
		common.Symbol_ID, // normal funcs
		common.Identifier, // foreign funcs
	},
	args: []Operand,
}

Indirect_Call :: struct {
	dest: Writable,
	func: Operand,
	args: []Operand,
}

Intrinsic :: struct {
	dest: Writable,
	id:   common.Identifier,
	args: []Operand,
}

Debug_Marker :: struct {
	span: common.Span,
}

@(rodata)
OVERFLOW_MODE_MNEMONICS := [Overflow_Mode]string {
	.None     = "",
	.Wrap     = ".wr",
	.Checked  = ".chk",
	.Saturate = ".sat",
	.Panic    = "!",
}
