package ast

import "../../common"

Func_Definition :: struct {
	span:        Span,
	name:        Name,
	params:      []^Formal_Parameter,
	returns:     ^Func_Return,
	error_type:  Type_Expression,
	fallible:    bool,
	requires:    Capability_Expression,
	body:        ^Block,
	annotations: []^Annotation,
}

Func_Signature :: struct {
	span:        Span,
	name:        Maybe(Name),
	params:      []^Formal_Parameter,
	returns:     ^Func_Return,
	error_type:  Type_Expression,
	fallible:    bool,
	requires:    Capability_Expression,
	annotations: []^Annotation,
}

Formal_Parameter :: struct {
	span:    Span,
	name:    Name,
	type:    Type_Expression,
	unit:    Declared_Unit,
	default: Expression,
	flags:   Parameter_Flags,
}

Parameter_Flags :: common.Parameter_Flags

Func_Return :: struct {
	span: Span,
	type: Type_Expression,
	unit: Declared_Unit,
}

Func_Overload_Group :: struct {
	span:      Span,
	name:      Name,
	overloads: []Qualified_Name,
}

Annotation :: struct {
	span: Span,
	base: Qualified_Name,
	args: []Argument,
}

Annotation_Def :: struct {
	span:        Span,
	name:        Name,
	args:        []^Formal_Parameter,
	annotations: []^Annotation,
}

Argument :: struct {
	span: Span,
	name: Maybe(Name),
	expr: Expression,
}
