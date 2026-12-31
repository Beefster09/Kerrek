package ast

import "../../common"
import "../../common/exact"
import "../lexer"

Expression :: union {
	^Name_Expr,
	^Placeholder_Expr,
	^Field_Access_Expr,
	^Scalar_Literal_Expr,
	^Simple_Literal_Expr,
	^Typed_Zero_Expr,
	^Implicit_Enum_Expr,
	^Move_Expr,
	^Binop_Expr,
	^Unary_Expr,
	^Address_Of_Expr,
	^Dereference_Expr,
	^Cast_Expr,
	^Unit_Conversion_Expr,
	^Unit_Reinterpret_Expr,
	^Index_Expr,
	^Callish_Expr,
	^Aggregate_Expr,
	^Recover_Expr,
	Type_Expression,
	^Block,
}

Name_Expr :: struct {
	span: Span,
	name: Name,
}

Placeholder_Expr :: struct {
	span: Span,
}

Field_Access_Expr :: struct {
	span:  Span,
	base:  Expression,
	field: Name,
}

Scalar_Literal_Expr :: struct {
	span:   Span,
	value:  exact.Rat,
	format: lexer.Number_Format,
	digits: i32,
	scale:  i32,
	unit:   ^Compound_Unit,
}

Simple_Literal_Expr :: struct {
	span:  Span,
	value: common.Primitive_Value,
}

Typed_Zero_Expr :: struct {
	span: Span,
	type: Type_Expression,
}

Implicit_Enum_Expr :: struct {
	span:    Span,
	name:    Name,
	payload: Expression,
}

Move_Expr :: struct {
	span: Span,
	expr: Expression,
}
Binop_Expr :: struct {
	span: Span,
	op:   common.Binary_Op,
	lhs:  Expression,
	rhs:  Expression,
}

Unary_Expr :: struct {
	span: Span,
	op:   common.Unary_Op,
	expr: Expression,
}

Address_Of_Expr :: struct {
	span: Span,
	expr: Expression,
}

Dereference_Expr :: struct {
	span: Span,
	expr: Expression,
}

Cast_Expr :: struct {
	span: Span,
	expr: Expression,
	to:   Type_Expression,
}

Unit_Conversion_Expr :: struct {
	span: Span,
	expr: Expression,
	to:   ^Compound_Unit,
}

Unit_Reinterpret_Expr :: struct {
	span:     Span,
	expr:     Expression,
	new_unit: Declared_Unit,
}

Index_Expr :: struct {
	span:       Span,
	collection: Expression,
	args:       []Index_Argument,
}

Index_Argument :: union {
	Expression,
	^Index_Slice,
	^Dimension_Spread,
}

Index_Slice :: struct {
	span:  Span,
	start: Expression,
	end:   Expression,
	step:  Expression,
}

Dimension_Spread :: struct {
	span: Span,
}

Callish_Expr :: struct {
	span:   Span,
	callee: Expression,
	args:   []Argument,
}

Aggregate_Expr :: struct {
	span:     Span,
	type:     Expression,
	elements: []Aggregate_Element,
}

Aggregate_Element :: union {
	Expression,
	^Field_Aggregate_Element,
	^Mapping_Aggregate_Element,
}

Field_Aggregate_Element :: struct {
	span:  Span,
	field: Name,
	value: Expression,
}

Mapping_Aggregate_Element :: struct {
	span:  Span,
	key:   Expression,
	value: Expression,
}

Recover_Expr :: struct {
	span:    Span,
	expr:    Expression,
	on_fail: Expression,
}


expression_span :: proc "contextless" (expr: Expression) -> Span {
	switch expr in expr {
	case ^Name_Expr:
		return expr.span
	case ^Placeholder_Expr:
		return expr.span
	case ^Field_Access_Expr:
		return expr.span
	case ^Scalar_Literal_Expr:
		return expr.span
	case ^Simple_Literal_Expr:
		return expr.span
	case ^Typed_Zero_Expr:
		return expr.span
	case ^Implicit_Enum_Expr:
		return expr.span
	case ^Move_Expr:
		return expr.span
	case ^Binop_Expr:
		return expr.span
	case ^Unary_Expr:
		return expr.span
	case ^Address_Of_Expr:
		return expr.span
	case ^Dereference_Expr:
		return expr.span
	case ^Cast_Expr:
		return expr.span
	case ^Unit_Conversion_Expr:
		return expr.span
	case ^Unit_Reinterpret_Expr:
		return expr.span
	case ^Index_Expr:
		return expr.span
	case ^Callish_Expr:
		return expr.span
	case ^Aggregate_Expr:
		return expr.span
	case ^Recover_Expr:
		return expr.span
	case Type_Expression:
		return type_span(expr)
	case ^Block:
		return expr.span
	}

	return {}
}


index_arg_span :: proc "contextless" (arg: Index_Argument) -> Span {
	switch arg in arg {
	case Expression:
		return expression_span(arg)
	case ^Index_Slice:
		return arg.span
	case ^Dimension_Spread:
		return arg.span
	}

	return {}
}
