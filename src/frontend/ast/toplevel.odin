package ast

import "base:intrinsics"
import "core:mem"

import "../../common"

File :: struct {
	source:       ^common.Source_File,
	imports:      []^Import,
	declarations: []Top_Level_Declaration,
	node_arena:   ^mem.Dynamic_Arena,
}

Top_Level_Item :: intrinsics.type_merge(Top_Level_Declaration, union {
		^Import,
		^Annotation,
	})

Top_Level_Declaration :: union {
	^Constant_Def,
	^Global_Variable,
	^Type_Alias,
	^Annotation_Def,
	^Unit_Decl,
	^Unit_Alias_Decl,
	^Capability_Decl,
	^Func_Definition,
	^Struct_Def,
	^Enum_Def,
	^Interface,
	^Interface_Impl,
	^Foreign_Block,
}

Import :: struct {
	span:        Span,
	namespace:   Name,
	root:        Import_Root,
	path:        []Import_Path_Element,
	using_names: []Name,
	annotations: []^Annotation,
}

Import_Root :: union {
	Name, // collection
	Ancestor, // number of parent directories up
	Project_Root, // leading / i.e. absolute from project root
}

Project_Root :: struct {}
Ancestor :: int

Import_Path_Element :: struct {
	span: Span,
	pkg:  union {
		string,
		common.Identifier,
	},
}

Constant_Def :: struct {
	span:        Span,
	name:        Name,
	type:        Type_Expression,
	unit:        Declared_Unit,
	expr:        Expression,
	annotations: []^Annotation,
}

Global_Variable :: struct {
	span:        Span,
	name:        Name,
	type:        Type_Expression,
	unit:        Declared_Unit,
	expr:        Expression,
	annotations: []^Annotation,
}

Foreign_Block :: struct {
	span:        Span,
	abi_id:      common.Identifier,
	functions:   []^Func_Signature,
	variables:   []^Global_Variable,
	annotations: []^Annotation,
}
