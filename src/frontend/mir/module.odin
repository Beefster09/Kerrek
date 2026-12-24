package mir

import "../../common"
import "../hir"


// Modules aka translation units
Module :: struct {
	type_defs: []Type_Def,
	globals:   []Global_Var_Def,
	functions: []Function,
	entry:     ^Function,
	pre_entry: ^Function,
}

Function :: struct {
	id:     common.Symbol_ID,
	name:   common.Identifier,
	params: []Parameter_Def,
	ret:    Type,
	err:    Type,
	flags:  hir.Func_Flags,
	locals: []Local_Var_Def,
	blocks: []Block,
}

Block_ID :: distinct int
Block :: struct {
	id:  Block_ID,
	ops: []Instruction,
	end: Terminator,
}

Global_Var_ID :: distinct int
Global_Var_Def :: struct {
	span:  common.Span,
	id:    Global_Var_ID,
	name:  common.Identifier,
	type:  Type,
	flags: hir.Global_Variable_Flags,
}

Local_Var_Index :: distinct int
Local_Var_Def :: struct {
	span: common.Span,
	id:   Local_Var_Index,
	name: common.Identifier,
	type: Type,
}

Parameter_Index :: distinct int
Parameter_Def :: struct {
	span:  common.Span,
	index: Parameter_Index,
	name:  common.Identifier,
	type:  Type,
}
