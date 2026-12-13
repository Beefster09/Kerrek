package mir

import "../../common"


Primitive_Operand :: union {
	Constant,
	Temp,
	Local_Var,
	Global_Var,
	Parameter,
}
Operand :: union {
	Constant,
	Temp,
	Local_Var,
	Global_Var,
	Parameter,
	Field_Of,
	Index_Of,
	Indirect_Operand,
}
Writable :: union {
	// nil means discard
	New_Temp,
	Local_Var,
	Global_Var,
	Field_Of,
	Index_Of,
	Indirect_Operand,
}


Discard :: struct {}

Global_Var :: struct {
	id: Global_Var_ID,
}

Local_Var :: struct {
	id: Local_Var_Index,
}

Temp_Index :: distinct int
New_Temp :: struct {
	id:   Temp_Index,
	type: Type,
}
Temp :: struct {
	id: Temp_Index,
}

Parameter :: struct {
	index: Parameter_Index,
}

Field_Of :: struct {
	base:  Primitive_Operand,
	field: common.Identifier,
}

Index_Of :: struct {
	base: Primitive_Operand,
	elem: Primitive_Operand,
}

i256 :: common.i256
Constant :: union {
	i256,
	i128,
	i64,
	i32,
	i16,
	i8,
	u128,
	u64,
	u32,
	u16,
	u8,
	f64,
	f32,
	f16,
	bool,
	string,
	// and nil, implicitly
}

Indirect_Operand :: struct {
	ptr:    Address_Operand,
	offset: Primitive_Operand,
	deref:  int, // number of times to dereference
	type:   Type,
}

// CONSIDER: use Indirect_Operand for both Field_Of and Index_Of

Address_Operand :: union {
	Temp,
	Local_Var,
	Global_Var,
	Parameter,
	Field_Of,
	Index_Of,
}

as_primitive_operand :: proc {
	_gen2prim,
	_addr2prim,
}

as_address_operand :: proc {
	_gen2addr,
	_prim2addr,
}

as_general_operand :: proc {
	_prim2gen,
	_addr2gen,
}

_gen2prim :: proc(x: Operand) -> Primitive_Operand {
	switch x in x {
	case Constant:
		return x
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	case Field_Of:
		panic("cannot convert Field_Of to primitive operand")
	case Index_Of:
		panic("cannot convert Index_Of to primitive operand")
	case Indirect_Operand:
		panic("cannot convert Indirect_Operand to primitive operand")
	}

	unreachable()
}

_addr2prim :: proc(x: Address_Operand) -> Primitive_Operand {
	switch x in x {
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	case Field_Of:
		panic("cannot convert Field_Of to primitive operand")
	case Index_Of:
		panic("cannot convert Index_Of to primitive operand")
	}

	unreachable()
}

_gen2addr :: proc(x: Operand) -> Address_Operand {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to address operand")
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	case Field_Of:
		return x
	case Index_Of:
		return x
	case Indirect_Operand:
		panic("cannot convert Indirect_Operand to address operand")
	}

	unreachable()
}

_prim2addr :: proc(x: Primitive_Operand) -> Address_Operand {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to address operand")
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	}

	unreachable()
}

_prim2gen :: proc(x: Primitive_Operand) -> Operand {
	switch x in x {
	case Constant:
		return x
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	}

	unreachable()
}

_addr2gen :: proc(x: Address_Operand) -> Operand {
	switch x in x {
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	case Field_Of:
		return x
	case Index_Of:
		return x
	}

	unreachable()
}
