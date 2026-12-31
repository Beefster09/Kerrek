package hir

import "../../common"
import "../../common/exact"


_Expr_Header :: struct {
	span:      Span,
	using _tu: Type_And_Unit,
}

Expression :: union {
	^Var_Expr,
	^Const_Expr,
	^Field_Access_Expr,
	^Enum_Value,
	^Move_Expr,
	^Condition_Expr,
	^Binop_Expr,
	^Unary_Expr,
	^Power_Expr,
	^Address_Of_Expr,
	^Dereference_Expr,
	^Ptr_Add_Expr,
	^Cast_Expr,
	^Unit_Conversion_Expr,
	^Unit_Reinterpret_Expr,
	^Index_Expr,
	^Static_Func_Expr,
	^Static_Call_Expr,
	^Dynamic_Call_Expr,
	^Intrinsic_Call_Expr,
	^Recover_Expr,
	^Evaluate_Once,
	Type,
	^Poison,
}

Evaluate_Once :: struct {
	expr: Expression,
	key:  Evaluate_Once_Key,
}
Evaluate_Once_Key :: distinct u64

Nil_Of :: struct {
	type: Type,
}

Zero_Of :: struct {
	type: Type,
}

Value :: union {
	i8,
	u8,
	i16,
	u16,
	i32,
	u32,
	i64,
	u64,
	i128,
	u128,
	exact.Decimal,
	f16,
	f32,
	f64,
	string,
	bool,
	Nil_Of,
	Zero_Of,
}

Var_Expr :: struct {
	using _:    _Expr_Header,
	references: Symbol,
}

Const_Expr :: struct {
	using _: _Expr_Header,
	value:   Value,
}

Field_Access_Expr :: struct {
	using _: _Expr_Header,
	base:    Expression,
	field:   Name,
}

Enum_Value :: struct {
	using _:   _Expr_Header,
	enum_type: ^Enum_Type,
	variant:   int,
	payload:   Expression,
}

Move_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
}

Condition_Expr :: struct {
	using _:   _Expr_Header,
	condition: Expression,
	if_true:   Expression,
	if_false:  Expression,
}

Binop_Expr :: struct {
	using _: _Expr_Header,
	op:      common.Binary_Op,
	lhs:     Expression,
	rhs:     Expression,
}

Unary_Expr :: struct {
	using _: _Expr_Header,
	op:      common.Unary_Op,
	expr:    Expression,
}

Power_Expr :: struct {
	using _:  _Expr_Header,
	base:     Expression,
	exponent: int,
}

Address_Of_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
}

Ptr_Add_Expr :: struct {
	using _: _Expr_Header,
	ptr:     Expression,
	offset:  Expression,
}

Dereference_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
}

Cast_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
	to:      Type,
	kind:    Cast_Kind,
}

Cast_Kind :: enum {
	Conversion,
	Transmute, // unsafe.transmute(type, value) - reinterpret the bits of the value as if they were a different type
	Pointer, // unsafe.ptr_cast(type, value) - treat the pointer as if it is pointing to a different type
}

Unit_Conversion_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
	factor:  exact.Rat,
}

Unit_Reinterpret_Expr :: struct {
	using _: _Expr_Header,
	expr:    Expression,
}

Index_Expr :: struct {
	using _:    _Expr_Header,
	collection: Expression,
	args:       []Index_Argument,
}

Index_Argument :: union {
	Expression,
	^Index_Slice,
}

Index_Slice :: struct {
	span:  Span,
	start: Expression,
	end:   Expression,
	step:  Expression,
}

Static_Func_Expr :: struct {
	span: Span,
	func: Static_Func,
}

Static_Call_Expr :: struct {
	using _: _Expr_Header,
	func:    Static_Func,
	args:    []Expression,
}

Dynamic_Call_Expr :: struct {
	using _: _Expr_Header,
	callee:  Expression,
	args:    []Expression,
}

Intrinsic_Call_Expr :: struct {
	using _:   _Expr_Header,
	intrinsic: Identifier,
	args:      []Expression,
}

Recover_Expr :: struct {
	span:    Span,
	expr:    Expression,
	on_fail: union {
		Expression,
		^Block,
	},
}


expression_span :: proc "contextless" (expr: Expression) -> Span {
	switch node in expr {
	case ^Var_Expr:
		return node.span
	case ^Const_Expr:
		return node.span
	case ^Field_Access_Expr:
		return node.span
	case ^Enum_Value:
		return node.span
	case ^Move_Expr:
		return node.span
	case ^Condition_Expr:
		return node.span
	case ^Binop_Expr:
		return node.span
	case ^Unary_Expr:
		return node.span
	case ^Power_Expr:
		return node.span
	case ^Address_Of_Expr:
		return node.span
	case ^Dereference_Expr:
		return node.span
	case ^Ptr_Add_Expr:
		return node.span
	case ^Cast_Expr:
		return node.span
	case ^Unit_Conversion_Expr:
		return node.span
	case ^Unit_Reinterpret_Expr:
		return node.span
	case ^Index_Expr:
		return node.span
	case ^Static_Func_Expr:
		return node.span
	case ^Static_Call_Expr:
		return node.span
	case ^Dynamic_Call_Expr:
		return node.span
	case ^Intrinsic_Call_Expr:
		return node.span
	case ^Recover_Expr:
		return node.span
	case ^Evaluate_Once:
		return expression_span(node.expr)
	case Type:
		return {}
	case ^Poison:
		return node.span
	}
	return {}
}

type_and_unit :: proc "contextless" (expr: Expression) -> (Type, Realized_Unit, bool) {
	switch node in expr {
	case ^Var_Expr:
		return node.type, node.unit, true
	case ^Const_Expr:
		return node.type, node.unit, true
	case ^Field_Access_Expr:
		return node.type, node.unit, true
	case ^Enum_Value:
		return node.type, node.unit, true
	case ^Move_Expr:
		return node.type, node.unit, true
	case ^Condition_Expr:
		return node.type, node.unit, true
	case ^Binop_Expr:
		return node.type, node.unit, true
	case ^Unary_Expr:
		return node.type, node.unit, true
	case ^Power_Expr:
		return node.type, node.unit, true
	case ^Address_Of_Expr:
		return node.type, node.unit, true
	case ^Dereference_Expr:
		return node.type, node.unit, true
	case ^Ptr_Add_Expr:
		return node.type, node.unit, true
	case ^Cast_Expr:
		return node.type, node.unit, true
	case ^Unit_Conversion_Expr:
		return node.type, node.unit, true
	case ^Unit_Reinterpret_Expr:
		return node.type, node.unit, true
	case ^Index_Expr:
		return node.type, node.unit, true
	case ^Static_Func_Expr:
		switch func in node.func {
		case ^Func_Definition:
			return func.type, Indeterminate_Unit.No_Unit, true
		case ^Foreign_Function:
			return func.type, Indeterminate_Unit.No_Unit, true
		}
	case ^Static_Call_Expr:
		return node.type, node.unit, node.type != nil && node.unit != nil
	case ^Dynamic_Call_Expr:
		return node.type, node.unit, node.type != nil && node.unit != nil
	case ^Intrinsic_Call_Expr:
		return node.type, node.unit, node.type != nil && node.unit != nil
	case ^Recover_Expr:
		return type_and_unit(node.expr)
	case ^Evaluate_Once:
		return type_and_unit(node.expr)
	case Type:
		return Primitive_Type.TypeID, Indeterminate_Unit.No_Unit, true
	case ^Poison, nil:
	}
	return nil, nil, false
}

set_unit :: proc "contextless" (expr: ^Expression, unit: Realized_Unit) {
	switch &node in expr {
	case ^Var_Expr:
		node.unit = unit
	case ^Const_Expr:
		node.unit = unit
	case ^Field_Access_Expr:
		node.unit = unit
	case ^Enum_Value:
		node.unit = unit
	case ^Move_Expr:
		node.unit = unit
	case ^Condition_Expr:
		node.unit = unit
	case ^Binop_Expr:
		node.unit = unit
	case ^Unary_Expr:
		node.unit = unit
	case ^Power_Expr:
		node.unit = unit
	case ^Address_Of_Expr:
		node.unit = unit
	case ^Dereference_Expr:
		node.unit = unit
	case ^Ptr_Add_Expr:
		node.unit = unit
	case ^Cast_Expr:
		node.unit = unit
	case ^Unit_Conversion_Expr:
		node.unit = unit
	case ^Unit_Reinterpret_Expr:
		node.unit = unit
	case ^Index_Expr:
		node.unit = unit
	case ^Static_Call_Expr:
		node.unit = unit
	case ^Dynamic_Call_Expr:
		node.unit = unit
	case ^Intrinsic_Call_Expr:
		node.unit = unit
	case ^Recover_Expr:
		set_unit(&node.expr, unit)
	case ^Evaluate_Once:
		set_unit(&node.expr, unit)
	case ^Poison, ^Static_Func_Expr, Type, nil:
	}
}

has_value :: proc "contextless" (expr: Expression) -> bool {
	#partial switch node in expr {
	case ^Dynamic_Call_Expr:
		return node.type != nil && node.unit != nil
	case ^Static_Call_Expr:
		return node.type != nil && node.unit != nil
	case ^Recover_Expr:
		return has_value(node.expr)
	case ^Evaluate_Once:
		return has_value(node.expr)
	case ^Poison, nil:
		return false
	case:
		return true
	}
}
