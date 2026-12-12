package hir

import "base:runtime"
import "core:mem"

import "../../common"
import "../units"


Span :: common.Span
Symbol_ID :: common.Symbol_ID
Identifier :: common.Identifier
Name :: common.Name


Module :: struct {
	entry_point:     ^Func_Definition,
	types:           []Type_Definition,
	funcs:           []^Func_Definition,
	variables:       []^Global_Variable,
	units:           []^Base_Unit,
	capabilities:    []^Capability,
	annotations:     []^Annotation_Def,
	foreign_funcs:   []^Foreign_Function,
	runtime_symbols: map[Identifier]Symbol,
	arena:           mem.Dynamic_Arena,
	allocator:       runtime.Allocator,
}

init :: proc(tu: ^Module) {
	mem.dynamic_arena_init(&tu.arena)
	tu.allocator = mem.dynamic_arena_allocator(&tu.arena)
}

destroy :: proc(tu: ^Module) {
	mem.dynamic_arena_destroy(&tu.arena)
	tu^ = {}
}

_Symbol_Header :: struct {
	span: Span,
	id:   Symbol_ID,
	name: Name,
}

Symbol :: union {
	^Annotation_Def,
	^Global_Variable,
	^Base_Unit,
	^Capability,
	^Local_Variable,
	^Formal_Parameter,
	^Foreign_Function,
	^Func_Definition,
	^Func_Overload_Group,
	^Func_Return,
	^Struct_Type,
	^Interface,
	^Interface_Impl,
	^Enum_Type,
	^Distinct_Type,
	// ^Fact,
}

Type_Definition :: union {
	^Struct_Type,
	^Interface,
	^Enum_Type,
	^Distinct_Type,
}

Annotation_Def :: struct {
	using _:     _Symbol_Header,
	params:      []^Formal_Parameter,
	annotations: []^Annotation,
}

Annotation :: struct {
	span:       Span,
	definition: ^Annotation_Def,
	args:       []Argument, // possibly should be limited to literals that can be encoded into a readonly segment of the executable
}

Argument :: struct {
	span: Span,
	name: Maybe(Identifier),
	expr: Expression,
}

Global_Variable :: struct {
	using _:     _Symbol_Header,
	type:        Type,
	unit:        Realized_Unit,
	expr:        Expression,
	annotations: []^Annotation,
}

Base_Unit :: struct {
	using _:     _Symbol_Header,
	annotations: []^Annotation,
}

Realized_Unit :: union {
	units.Compound_Unit,
	Indeterminate_Unit,
}

Indeterminate_Unit :: enum {
	Flexible,
	No_Unit,
}

Fact :: struct {
	using _:     _Symbol_Header,
	annotations: []^Annotation,
}

Capability :: struct {
	using _:     _Symbol_Header,
	annotations: []^Annotation,
}

Capability_Expression :: union {
	^Capability,
	^Capability_All_Of,
	^Capability_Any_Of,
}

Capability_All_Of :: struct {
	span: Span,
	subs: []Capability_Expression,
}

Capability_Any_Of :: struct {
	span: Span,
	subs: []Capability_Expression,
}

// Poison nodes are used to mark translation failure points in an effort to avoid duplicate diagnostics
Poison :: struct {
	span: Span,
}


span :: proc {
	expression_span,
	statement_span,
	symbol_span,
}

symbol_span :: proc(symbol: Symbol) -> Span {
	switch sym in symbol {
	case ^Annotation_Def:
		return sym.span
	case ^Global_Variable:
		return sym.span
	case ^Base_Unit:
		return sym.span
	case ^Capability:
		return sym.span
	case ^Local_Variable:
		return sym.span
	case ^Formal_Parameter:
		return sym.span
	case ^Foreign_Function:
		return sym.span
	case ^Func_Definition:
		return sym.span
	case ^Func_Overload_Group:
		return sym.span
	case ^Func_Return:
		return sym.span
	case ^Struct_Type:
		return sym.span
	case ^Interface:
		return sym.span
	case ^Interface_Impl:
		return sym.span
	case ^Enum_Type:
		return sym.span
	case ^Distinct_Type:
		return sym.span
	}

	return {}
}
