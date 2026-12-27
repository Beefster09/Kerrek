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
	Place,
}

Writable :: union {
	// nil means discard
	New_Temp,
	Local_Var,
	Global_Var,
	Place,
}

Place :: struct {
	base:       Place_Base,
	projection: []Projection_Step,
}

Place_Base :: union {
	Temp,
	Local_Var,
	Global_Var,
	Parameter,
}

Projection_Step :: union {
	Pointer_Cast,
	Dereference,
	Index_Of,
	Field_Of,
	Byte_Offset,
}

Pointer_Cast :: struct {
	type: Pointer_Type,
}
Dereference :: struct {}
Index_Of :: struct {
	index: Primitive_Operand,
}
Field_Of :: struct {
	field: common.Identifier,
}
Byte_Offset :: struct {
	offset:   Primitive_Operand,
	// end_type is necessary because in C you have to cast to char* to offset by byte
	end_type: Type,
}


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

Constant :: union {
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

as_primitive_operand :: proc {
	_gen2prim,
	_wri2prim,
	_base2prim,
}

as_writable_operand :: proc {
	_gen2wri,
	_prim2wri,
	_base2wri,
}

as_general_operand :: proc {
	_prim2gen,
	_wri2gen,
	_base2gen,
}

as_place_base :: proc {
	_gen2base,
	_prim2base,
	_wri2base,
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
	case Place:
		panic("cannot convert Place to primitive operand")
	}

	unreachable()
}

_wri2prim :: proc(x: Writable) -> Primitive_Operand {
	switch x in x {
	case New_Temp:
		return Temp{x.id}
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Place:
		panic("cannot convert Place to primitive operand")
	}

	unreachable()
}

_gen2wri :: proc(x: Operand) -> Writable {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to address operand")
	case Temp:
		panic("existing temporaries are not writable")
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		panic("parameters are not writable")
	case Place:
		return x
	}

	unreachable()
}

_prim2wri :: proc(x: Primitive_Operand) -> Writable {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to address operand")
	case Temp:
		panic("existing temporaries are not writable")
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		panic("parameters are not writable")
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

_base2prim :: proc(x: Place_Base) -> Primitive_Operand {
	switch x in x {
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

_base2wri :: proc(x: Place_Base) -> Writable {
	switch x in x {
	case Temp:
		panic("existing temporaries are not writable")
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		panic("parameters are not writable")
	}

	unreachable()
}

_base2gen :: proc(x: Place_Base) -> Operand {
	switch x in x {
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

_wri2gen :: proc(x: Writable) -> Operand {
	switch x in x {
	case New_Temp:
		return Temp{x.id}
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Place:
		return x
	}

	unreachable()
}

_gen2base :: proc(x: Operand) -> Place_Base {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to place base")
	case Temp:
		return x
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Parameter:
		return x
	case Place:
		return x.base
	}

	unreachable()
}

_prim2base :: proc(x: Primitive_Operand) -> Place_Base {
	switch x in x {
	case Constant:
		panic("cannot convert Constant to place base")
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

_wri2base :: proc(x: Writable) -> Place_Base {
	switch x in x {
	case New_Temp:
		return Temp{x.id}
	case Local_Var:
		return x
	case Global_Var:
		return x
	case Place:
		return x.base
	}

	unreachable()
}

get_int :: proc {
	_const_get_int,
}
_const_get_int :: proc(constant: Constant) -> Maybe(int) {
	switch c in constant {
	case i128:
		return int(c)
	case i64:
		return int(c)
	case i32:
		return int(c)
	case i16:
		return int(c)
	case i8:
		return int(c)
	case u128:
		return int(c)
	case u64:
		return int(c)
	case u32:
		return int(c)
	case u16:
		return int(c)
	case u8:
		return int(c)
	case f64:
		return nil
	case f32:
		return nil
	case f16:
		return nil
	case bool:
		return nil
	case string:
		return nil
	}
	return nil
}
