package resolver


import "../../common"
import "../ast"
import "../hir"
import "../units"

ast_pkg :: ast
hir_pkg :: hir


Symbol_ID :: common.Symbol_ID
Identifier :: common.Identifier

_Symbol_Header :: struct {
	id:         Symbol_ID,
	name:       Identifier,
	state:      enum {
		Unseen,
		Processing,
		Done,
		Failed,
	},
	defined_in: ^File,
}

Symbol :: union {
	^Function,
	^Foreign_Function,
	^Type_Alias,
	^Distinct_Type,
	^Struct_Type,
	^Enum_Type,
	^Interface_Type,
	^Interface_Impl,
	^Constant,
	^Global_Variable,
	^Local_Variable,
	^Base_Unit,
	^Unit_Alias,
	^Capability,
	^Annotation,
	^Formal_Parameter,
	^Import,
	^Builtin,
}

symbol_header :: proc(symbol: Symbol) -> ^_Symbol_Header {
	switch value in symbol {
	case ^Function:
		return &value.header
	case ^Foreign_Function:
		return &value.header
	case ^Type_Alias:
		return &value.header
	case ^Distinct_Type:
		return &value.header
	case ^Struct_Type:
		return &value.header
	case ^Enum_Type:
		return &value.header
	case ^Interface_Impl:
		return &value.header
	case ^Interface_Type:
		return &value.header
	case ^Constant:
		return &value.header
	case ^Global_Variable:
		return &value.header
	case ^Local_Variable:
		return &value.header
	case ^Base_Unit:
		return &value.header
	case ^Unit_Alias:
		return &value.header
	case ^Capability:
		return &value.header
	case ^Annotation:
		return &value.header
	case ^Formal_Parameter:
		return &value.header
	case ^Import, ^Builtin:
		return nil
	}

	return nil
}

Function :: struct {
	using header:   _Symbol_Header,
	ast:            ^ast.Func_Definition,
	hir:            ^hir.Func_Definition,
	deprecated_msg: Maybe(string),
}

Foreign_Function :: struct {
	using header:      _Symbol_Header,
	ast:               ^ast.Func_Signature,
	hir:               ^hir.Foreign_Function,
	abi_id:            Identifier,
	block_annotations: []^ast_pkg.Annotation,
}

Type_Alias :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Type_Alias,
	hir:          hir.Type,
}

Distinct_Type :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Type_Alias,
	hir:          ^hir.Distinct_Type,
}

Struct_Type :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Struct_Def,
	hir:          ^hir.Struct_Type,
}

Enum_Type :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Enum_Def,
	hir:          ^hir.Enum_Type,
}

Interface_Type :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Interface,
	hir:          ^hir.Interface,
}

Interface_Impl :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Interface_Impl,
	hir:          ^hir.Interface_Impl,
}

Type_Definition :: union {
	^Type_Alias,
	^Distinct_Type,
	^Struct_Type,
	^Enum_Type,
}

Constant :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Constant_Def,
	value:        Comptime_Value,
}

Global_Variable :: struct {
	using header:  _Symbol_Header,
	ast:           ^ast.Global_Variable,
	hir:           ^hir.Global_Variable,
	foreign_block: ^ast_pkg.Foreign_Block,
}

Local_Variable :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Local_Variable,
	hir:          ^hir.Local_Variable,
}

Base_Unit :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Unit_Decl,
	hir:          ^hir.Base_Unit,
}

Unit_Alias :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Unit_Alias_Decl,
	canonical:    units.Compound_Unit,
	// These may still exist in the HIR for reflection purposes, e.g. printing
	// a kg m / s^2 as newtons.
}

Capability :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Capability_Decl,
	hir:          ^hir.Capability,
}

Annotation :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Annotation_Def,
	hir:          ^hir.Annotation_Def,
}

Formal_Parameter :: struct {
	using header: _Symbol_Header,
	ast:          ^ast.Formal_Parameter,
	hir:          ^hir.Formal_Parameter,
}

Package :: struct {
	name:            Identifier,
	defined_symbols: map[Identifier]Symbol,
	files:           []^File,
}

File :: struct {
	src:             ^common.Source_File,
	src_ast:         ^ast.File,
	imports:         map[Identifier]^Import,
	defined_symbols: [dynamic]Symbol,
	own_package:     ^Package,
}

Import :: struct {
	namespace: common.Name,
	pkg:       ^Package,
	use_names: []common.Name,
}
