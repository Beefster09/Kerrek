package hir

import "base:runtime"

import "../../common"

Func_Definition :: struct {
	using header: _Symbol_Header,
	params:       []^Formal_Parameter,
	ret:          ^Func_Return,
	err:          Type,
	requires:     Capability_Expression,
	flags:        Func_Flags,
	body:         ^Block,
	annotations:  []^Annotation,
	type:         ^Func_Type,
}

Foreign_Function :: struct {
	using header: _Symbol_Header,
	params:       []^Formal_Parameter,
	ret:          ^Func_Return,
	err:          Type,
	requires:     Capability_Expression,
	flags:        Func_Flags,
	annotations:  []^Annotation,
	type:         ^Func_Type,
	link_name:    Identifier,
	abi_id:       Identifier,
}

Static_Func :: union {
	^Func_Definition,
	^Foreign_Function,
}

Func_Overload_Group :: struct {
	using _:   _Symbol_Header,
	overloads: []^Func_Definition,
}

Formal_Parameter :: struct {
	using _: _Symbol_Header,
	type:    Type,
	unit:    Realized_Unit,
	default: Expression,
	flags:   Parameter_Flags,
}
Parameter_Flags :: common.Parameter_Flags

Func_Return :: struct {
	span: Span,
	type: Type,
	unit: Realized_Unit,
}

Func_Flags :: bit_set[Func_Flag;u32]
Func_Flag :: enum {
	Fallible,
	Pure,
	Diverges,
	No_Mangle,
}


func_derive_type :: proc(
	func: ^$FN,
	allocator: runtime.Allocator,
) where FN == Func_Definition ||
	FN == Foreign_Function {
	assert(func != nil)

	type := new(Func_Type, allocator)

	params := make([]Type_And_Unit, len(func.params), allocator)
	for p, i in func.params {
		params[i] = {
			type = p.type,
			unit = p.unit,
		}
	}

	return_value: ^Type_And_Unit
	if func.ret != nil {
		return_value = new(Type_And_Unit, allocator)
		return_value^ = {
			type = func.ret.type,
			unit = func.ret.unit,
		}
	}

	type^ = {
		params   = params,
		ret      = return_value,
		err      = func.err,
		flags    = func.flags,
		requires = func.requires,
	}
	func.type = type
}

params :: proc {
	static_func_params,
}

static_func_params :: proc(sf: Static_Func) -> []^Formal_Parameter {
	switch fn in sf {
	case ^Func_Definition:
		return fn.params
	case ^Foreign_Function:
		return fn.params
	}
	return nil
}
