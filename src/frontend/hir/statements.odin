package hir

import "../../common"

Statement :: union {
	^If_Statement,
	^Loop,
	^Local_Variable,
	^Return_Statement,
	^Fail_Statement,
	^Expr_Statement,
	^Assign_Statement,
	^Block,
	^Poison,
}

statement_span :: proc "contextless" (stmt: Statement) -> Span {
	switch stmt in stmt {
	case ^If_Statement:
		return stmt.span
	case ^Loop:
		return stmt.span
	case ^Local_Variable:
		return stmt.span
	case ^Return_Statement:
		return stmt.span
	case ^Fail_Statement:
		return stmt.span
	case ^Expr_Statement:
		return stmt.span
	case ^Assign_Statement:
		return stmt.span
	case ^Block:
		return stmt.span
	case ^Poison:
		return stmt.span
	}
	return {}
}

Local_Variable :: struct {
	using _:     _Symbol_Header,
	type:        Type,
	unit:        Realized_Unit,
	// A nil expression represents an explicitly unbound variable. Semantic
	// analysis materializes an implicit default as a typed Zero_Of constant.
	expr:        Expression,
	flags:       Local_Var_Flags,
	annotations: []^Annotation,
}
Local_Var_Flags :: bit_set[Local_Var_Flag]
Local_Var_Flag :: enum {
	Read_Only,
	Non_Addressible,
	Loop_Control,
}

Return_Statement :: struct {
	span:  Span,
	value: Expression,
}

Fail_Statement :: struct {
	span:  Span,
	value: Expression,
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

Block :: struct {
	span: Span,
	body: []Statement,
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

Loop :: struct {
	span:       Span,
	label:      Maybe(Name),
	init:       []^Local_Variable,
	pre_steps:  []Statement,
	post_steps: []Statement,
	condition:  Expression,
	cond_pos:   common.Loop_Condition_Position,
	body:       ^Block,
}
