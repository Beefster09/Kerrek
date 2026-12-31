package ast

import "../../common"

Statement :: union {
	^Return_Statement,
	^Fail_Statement,
	^Yield_Statement,
	^Break_Statement,
	^Continue_Statement,
	^Expr_Statement,
	^Assign_Statement,
	^Compound_Assign_Statement,
	^Local_Variable,
	^Constant_Def,
	^If_Statement,
	^Each_Loop,
	^Step_Loop,
	^Block,
}

Block :: struct {
	span: Span,
	body: []Statement,
}

Return_Statement :: struct {
	span:  Span,
	value: Expression,
}

Fail_Statement :: struct {
	span:  Span,
	value: Expression,
}

Yield_Statement :: struct {
	span:  Span,
	value: Expression,
}

Break_Statement :: struct {
	span:  Span,
	label: Maybe(Name),
}

Continue_Statement :: struct {
	span:  Span,
	label: Maybe(Name),
}

Expr_Statement :: struct {
	span: Span,
	expr: Expression,
}

Assign_Statement :: struct {
	span: Span,
	dest: Expression,
	expr: Expression,
}

Compound_Assign_Statement :: struct {
	span: Span,
	op:   common.Binary_Op,
	dest: Expression,
	expr: Expression,
}

Local_Variable :: struct {
	span: Span,
	name: Name,
	type: Type_Expression,
	unit: Declared_Unit,
	expr: union {
		Expression,
		Unbound_Var,
	},
}

Unbound_Var :: struct {
	span: Span,
}

If_Statement :: struct {
	span:      Span,
	condition: Expression,
	body:      ^Block,
	alt:       union {
		^Block,
		^If_Statement,
	},
}

Each_Loop :: struct {
	span:  Span,
	label: Maybe(Name),
	index: Maybe(Name),
	value: Name,
	over:  union {
		Expression,
		^Range_Expr,
	},
	body:  ^Block,
}

Range_Expr :: struct {
	span:      Span,
	start:     Expression,
	end:       Expression,
	by:        Expression,
	inclusive: bool,
}

Step_Loop :: struct {
	span:       Span,
	label:      Maybe(Name),
	init:       []^Local_Variable,
	pre_steps:  []Statement,
	post_steps: []Statement,
	condition:  Expression,
	cond_pos:   common.Loop_Condition_Position,
	body:       ^Block,
}
