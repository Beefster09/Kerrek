package ast

import "../../common"

// type definitions

Type_Alias :: struct {
	span:        Span,
	name:        Name,
	type:        Type_Expression,
	is_distinct: bool,
	annotations: []^Annotation,
}

Struct_Def :: struct {
	span:         Span,
	name:         Maybe(Name),
	fields:       []^Struct_Field,
	facts:        []^Fact_Decl,
	capabilities: []^Capability_Decl,
	annotations:  []^Annotation,
}

Struct_Field :: struct {
	span:        Span,
	name:        Name,
	type:        Type_Expression,
	unit:        Declared_Unit,
	requires:    Capability_Expression,
	annotations: []^Annotation,
}

Enum_Def :: struct {
	span:        Span,
	name:        Maybe(Name),
	variants:    []^Enum_Variant,
	annotations: []^Annotation,
}

Enum_Variant :: struct {
	span: Span,
	name: Maybe(Name),
	type: Type_Expression,
	slot: Expression,
}

Interface :: struct {
	span:         Span,
	name:         Name,
	type_params:  []Name,
	methods:      []Func_Signature,
	capabilities: []^Capability_Decl,
	annotations:  []^Annotation,
}

Interface_Impl :: struct {
	span:        Span,
	name:        Name,
	implements:  Qualified_Name,
	annotations: []^Annotation,
}

// type expressions

Type_Expression :: union {
	^Simple_Type,
	^Parametric_Type,
	^Generic_Type,
	^Optional_Type,
	^Pointer_Type,
	^Static_Array_Type,
	^Dynamic_Array_Type,
	^View_Type,
	^Type_With_Tags,
}

Simple_Type :: struct {
	span: Span,
	type: Qualified_Name,
}

Parametric_Type :: struct {
	span: Span,
	base: Qualified_Name,
	args: []Argument,
}

Generic_Type :: struct {
	span:  Span,
	name:  Name,
	bound: Type_Expression,
}

Optional_Type :: struct {
	span: Span,
	base: Type_Expression,
}

Pointer_Type :: struct {
	span:      Span,
	to:        Type_Expression,
	ownership: common.Pointer_Ownership,
}

Static_Array_Type :: struct {
	span:  Span,
	elem:  Type_Expression,
	shape: []Expression,
}

Dynamic_Array_Type :: struct {
	span: Span,
	elem: Type_Expression,
}

View_Type :: struct {
	span:       Span,
	elem:       Type_Expression,
	dimensions: Expression,
	ownership:  common.Pointer_Ownership,
}

Type_With_Tags :: struct {
	span: Span,
	base: Type_Expression,
	tags: []Qualified_Name,
}


type_span :: proc "contextless" (type: Type_Expression) -> Span {
	switch type in type {
	case ^Simple_Type:
		return type.span
	case ^Parametric_Type:
		return type.span
	case ^Generic_Type:
		return type.span
	case ^Optional_Type:
		return type.span
	case ^Pointer_Type:
		return type.span
	case ^Static_Array_Type:
		return type.span
	case ^Dynamic_Array_Type:
		return type.span
	case ^View_Type:
		return type.span
	case ^Type_With_Tags:
		return type.span
	}

	return {}
}
