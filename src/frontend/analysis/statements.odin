package analysis

import "core:fmt"
import "core:reflect"
import "core:slice"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"


build_block :: proc(
	ts: ^Translation_State,
	src: ^ast.Block,
	func: ^resolver.Function,
	outer_scope: resolver.Scope,
	body_prefix: []hir.Statement = nil,
) -> ^hir.Block {
	locals := resolver.temp_scope(outer_scope)

	block := new(hir.Block, ts.output.allocator)
	body := make([dynamic]hir.Statement, ts.output.allocator)

	if body_prefix != nil {
		append(&body, ..body_prefix)
	}

	all_ok := true

	process_stmts: for stmt in src.body {
		switch stmt in stmt {
		case ^ast.Block:
			inner := build_block(ts, stmt, func, &locals)
			if inner != nil {
				append(&body, inner)
			}

		case ^ast.Expr_Statement:
			expr, ok := build_expr(ts, stmt.expr, &locals)
			if !ok {
				continue process_stmts
			}
			if hir.has_value(expr) {
				diagnostics.emit(
					.Unused_Value,
					ast.expression_span(stmt.expr),
					"this expression returns a value, but it was not used",
				)
			}
			out := new(hir.Expr_Statement, ts.output.allocator)
			out.span = stmt.span
			out.expr = expr
			append(&body, out)

		case ^ast.Assign_Statement:
			assignment := _assign_stmt(ts, stmt, func, &locals)
			if assignment != nil {
				append(&body, assignment)
			}

		case ^ast.Compound_Assign_Statement:
			assignment := _compound_assign_stmt(ts, stmt, func, &locals)
			if assignment != nil {
				append(&body, assignment)
			}

		case ^ast.Local_Variable:
			variable := _define_local_var(ts, stmt, func, &locals, outer_scope)
			if variable != nil {
				append(&body, variable)
			}

		case ^ast.Constant_Def:
			same_name := false
			if name_expr, ok := stmt.expr.(^ast.Name_Expr); ok {
				same_name = name_expr.name.id == stmt.name.id
			}

			switch value in evaluate(ts, stmt.expr, &locals) {
			case Comptime_Value:
				symbol := resolver.new_symbol(ts.symbol_resolver, resolver.Constant, stmt.name.id)
				symbol.ast = stmt
				symbol.value = value
				symbol.state = .Done
				symbol.defined_in = func.defined_in
				resolver.define_local(
					&locals,
					stmt.name,
					symbol,
					warn_shadowing = {.Builtins, .Outer_Scopes} if same_name else {},
				)
			case Placeholder:
				diagnostics.emit(
					.Not_Compile_Time_Known,
					ast.expression_span(stmt.expr),
					"_ has no value and thus cannot be made into a constant",
				)
				all_ok = false
			case hir.Expression:
				if _, is_poison := value.(^hir.Poison); !is_poison {
					diagnostics.emit(
						.Not_Compile_Time_Known,
						ast.expression_span(stmt.expr),
						"this expression is not constant at compile time",
					)
				}
				all_ok = false
			case ^resolver.Import:
				diagnostics.emit(
					.Symbol_Not_Constant,
					ast.expression_span(stmt.expr),
					"imports cannot be aliased as constants",
				)
				all_ok = false
			case ^resolver.Builtin:
				diagnostics.emit(
					.Symbol_Not_Constant,
					ast.expression_span(stmt.expr),
					"builtins cannot be aliased as constants",
				)
				all_ok = false
			}

		case ^ast.If_Statement:
			if_stmt := _build_if_stmt(ts, stmt, func, &locals)
			if if_stmt == nil {
				all_ok = false
				continue process_stmts
			}
			append(&body, if_stmt)

		case ^ast.Each_Loop:
			loop := _build_each_loop(ts, stmt, func, &locals)
			if loop != nil {
				append(&body, loop)
			}

		case ^ast.Step_Loop:
			loop := _build_step_loop(ts, stmt, func, &locals)
			if loop != nil {
				append(&body, loop)
			}

		case ^ast.Return_Statement:
			ret := _build_return(ts, stmt, func, &locals)
			if ret == nil {
				all_ok = false
				continue process_stmts
			}

			append(&body, ret)

		case ^ast.Fail_Statement:
			ret := _build_fail(ts, stmt, func, &locals)
			if ret == nil {
				all_ok = false
				continue process_stmts
			}

			append(&body, ret)

		case ^ast.Yield_Statement:
			panic("TODO: yield")

		case ^ast.Break_Statement:
			panic("TODO: break")

		case ^ast.Continue_Statement:
			panic("TODO: continue")

		}
	}

	block^ = {
		span = src.span,
		body = body[:],
	}
	return block
}

_simple_stmt :: proc(
	ts: ^Translation_State,
	src: ast.Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> hir.Statement {
	#partial switch stmt in src {
	case ^ast.Expr_Statement:
		expr, ok := build_expr(ts, stmt.expr, scope)
		if !ok {
			return nil
		}
		if hir.has_value(expr) {
			diagnostics.emit(
				.Unused_Value,
				ast.expression_span(stmt.expr),
				"this expression returns a value, but it was not used",
			)
		}
		out := new(hir.Expr_Statement, ts.output.allocator)
		out.span = stmt.span
		out.expr = expr
		return out

	case ^ast.Assign_Statement:
		return _assign_stmt(ts, stmt, func, scope)

	case ^ast.Compound_Assign_Statement:
		return _compound_assign_stmt(ts, stmt, func, scope)

	case:
		fmt.panicf("not a simple statement: %T", reflect.get_union_variant(stmt))
	}

	unreachable()
}

_define_local_var :: proc(
	ts: ^Translation_State,
	stmt: ^ast.Local_Variable,
	func: ^resolver.Function,
	local_scope: ^resolver.Lexical_Scope,
	outer_scope: resolver.Scope,
) -> ^hir.Local_Variable {

	same_name := false
	if name_expr, ok := util.chain_extract(stmt.expr, ast.Expression, ^ast.Name_Expr); ok {
		same_name = name_expr.name.id == stmt.name.id
	}

	symbol := resolver.new_symbol(ts.symbol_resolver, resolver.Local_Variable, stmt.name.id)
	symbol.ast = stmt
	symbol.state = .Processing
	symbol.defined_in = func.defined_in

	resolver.define_local(
		local_scope,
		stmt.name,
		symbol,
		warn_shadowing = {} if same_name else {.Builtins, .Outer_Scopes},
	)

	variable := build_local_var(ts, stmt, local_scope, symbol.id)
	if variable != nil {
		symbol.hir = variable
		symbol.state = .Done
	} else {
		symbol.state = .Failed
	}
	return variable
}

build_local_var :: proc(
	ts: ^Translation_State,
	src: ^ast.Local_Variable,
	scope: resolver.Scope,
	id: hir.Symbol_ID,
) -> ^hir.Local_Variable {
	return #force_inline _build_var(ts, src, scope, id, hir.Local_Variable)
}

_build_var :: proc(
	ts: ^Translation_State,
	src: ^$A,
	scope: resolver.Scope,
	id: hir.Symbol_ID,
	$H: typeid,
) -> ^H where (A == ast.Local_Variable || A == ast.Global_Variable) &&
	(H == hir.Local_Variable when A == ast.Local_Variable else H == hir.Global_Variable) {
	IS_LOCAL :: A == ast.Local_Variable

	var_type: hir.Type
	if src.type != nil {
		ok: bool
		var_type, ok = build_type(ts, src.type, scope)
		if !ok {
			return nil
		}
	}

	unit: hir.Realized_Unit
	unit_is_inferred := false
	switch declared_unit in src.unit {
	case ^ast.Inferred_Unit:
		unit_is_inferred = true
	case ^ast.No_Unit, ^ast.Flexible_Unit, ^ast.Compound_Unit:
		ok: bool
		unit, ok = build_unit(ts, declared_unit, scope)
		if !ok {
			return nil
		}
	}

	expr: ast.Expression
	unbound := false
	when IS_LOCAL {
		switch value in src.expr {
		case ast.Expression:
			expr = value
		case ast.Unbound_Var:
			unbound = true
		}
	} else {
		expr = src.expr
	}

	value: hir.Expression
	if unbound {
		if var_type == nil {
			diagnostics.emit(
				.Missing_Variable_Type,
				src.span,
				"unbound variables must have a type",
			)
			return nil
		}
		if unit_is_inferred {
			unit = hir.Indeterminate_Unit.No_Unit
		}
	} else if expr != nil {
		built, ok := build_expr(ts, expr, scope, var_type)
		if !ok {
			return nil
		}
		if _, is_poison := built.(^hir.Poison); is_poison {
			return nil
		}

		value_type, value_unit, has_value := hir.type_and_unit(built)
		if !has_value {
			diagnostics.emit(
				.Assignment_Arity_Mismatch,
				ast.span(expr),
				"this expression does not return a value and therefore cannot be assigned to '%s'",
				src.name.id,
			)
			return nil
		}

		if var_type == nil {
			inference_ok: bool
			var_type, inference_ok = infer_type(value_type, src.span)
			if !inference_ok {
				return nil
			}
		}
		if unit_is_inferred {
			unit = value_unit
		}
		value = built
	} else {
		if var_type == nil {
			diagnostics.emit(
				.Missing_Variable_Type,
				src.span,
				"variables must specify a type or an initial value that implies a type",
			)
			return nil
		}
		if !is_zeroable(var_type) {
			diagnostics.emit(
				.Nonzeroable_Variable,
				src.span,
				"variable '%s' has a non-zeroable type and therefore must be given an initial value or be explicitly unbound",
				src.name,
			)
			return nil
		}
		if unit_is_inferred {
			unit = hir.Indeterminate_Unit.Flexible
		}

		zero := new(hir.Const_Expr, ts.output.allocator)
		zero^ = {
			span = common.collapse_span_to_end(src.span),
			value = hir.Zero_Of{type = var_type},
			type = var_type,
			unit = unit,
		}
		value = zero
	}

	when !IS_LOCAL {
		if value == nil {
			diagnostics.emit(
				.Unbound_Global_Variable,
				src.span,
				"global variables may not be unbound",
			)
			return nil
		}
	}

	result := new(H, ts.output.allocator)
	result^ = {
		span = src.span,
		id   = id,
		name = src.name,
		type = var_type,
		unit = unit,
		expr = value,
	}
	return result
}

_assign_stmt :: proc(
	ts: ^Translation_State,
	stmt: ^ast.Assign_Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> hir.Statement {
	switch dest in evaluate(ts, stmt.dest, scope) {
	case Comptime_Value:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			ast.span(stmt.dest),
			"constants are not assignable",
		)
		return nil

	case hir.Expression:
		if is_writable_here(ts, dest, func, scope) {
			lhs_type, _, lhs_type_ok := hir.type_and_unit(dest)
			value, value_ok := build_expr(
				ts,
				stmt.expr,
				scope,
				type_hint = lhs_type if lhs_type_ok else nil,
			)

			assign := _assign_common(ts, stmt.span, dest, value)
			if assign != nil {
				return assign
			} else {
				return nil
			}
		} else {
			// is_writable_here already emitted diagnostics
			return nil
		}

	case Placeholder:
		// ignore the result of the expression
		expr, ok := build_expr(ts, stmt.expr, scope)
		if !ok || expr == nil {
			return nil
		}
		out := new(hir.Expr_Statement, ts.output.allocator)
		out.span = stmt.span
		out.expr = expr
		return out

	case ^resolver.Import:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			ast.span(stmt.dest),
			"imports are not assignable",
		)
		return nil

	case ^resolver.Builtin:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			ast.span(stmt.dest),
			"builtins are not assignable",
		)
		return nil
	}

	unreachable()
}

_compound_assign_stmt :: proc(
	ts: ^Translation_State,
	stmt: ^ast.Compound_Assign_Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> ^hir.Assign_Statement {
	synthetic_binop := ast.Binop_Expr {
		span = stmt.span,
		op   = stmt.op,
		lhs  = stmt.dest,
		rhs  = stmt.expr,
	}
	dest, value: hir.Expression
	inner_dest: ^hir.Expression
	switch binop_result in _eval_binop(ts, &synthetic_binop, scope) {
	case Comptime_Value:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			ast.span(stmt.dest),
			"constants are not assignable",
		)
		return nil
	case hir.Expression:
		value = binop_result
		#partial switch expr in binop_result {
		case ^hir.Binop_Expr:
			dest = expr.lhs
			inner_dest = &expr.lhs

		case ^hir.Power_Expr:
			// algebraic exponentiation
			dest = expr.base
			inner_dest = &expr.base

		case ^hir.Condition_Expr:
			// boolean multiplication
			dest = expr.if_true
			inner_dest = &expr.if_true

		case ^hir.Poison, nil:
			return nil
		case:
			fmt.panicf("invalid expr result of binop: %T", reflect.get_union_variant(expr))
		}
	case ^resolver.Import, ^resolver.Builtin, Placeholder:
		unreachable()
	}

	if !is_writable_here(ts, dest, func, scope) {
		// diagnostics were already emitted
		return nil
	}

	once := ensure_once(ts, dest)
	inner_dest^ = once

	return _assign_common(ts, stmt.span, once, value)
}

_assign_common :: proc(
	ts: ^Translation_State,
	full_span: common.Span,
	dest, value: hir.Expression,
) -> ^hir.Assign_Statement {
	{
		_, dest_is_poison := dest.(^hir.Poison)
		_, value_is_poison := value.(^hir.Poison)
		if dest_is_poison || value_is_poison {
			return nil
		}
	}

	value := value
	dest_type, dest_unit, dest_type_ok := hir.type_and_unit(dest)
	value_type, value_unit, value_type_ok := hir.type_and_unit(value)

	if !value_type_ok {
		diagnostics.emit(
			.Assignment_Arity_Mismatch,
			hir.span(value),
			"this expression does not return a value",
		)
		return nil
	}

	if !is_assignable_to(dest_type, value_type) {
		diag := diagnostics.emit(
			.Assignment_Type_Mismatch,
			hir.span(value),
			"this expression is not assignable to %s",
			dest_type,
		)
		diagnostics.note(diag, "the type of this expression is %s", value_type)
		return nil
	}

	// TODO: implicit unit scaling

	if !types_equal(dest_type, value_type) {
		cast_expr := new(hir.Cast_Expr, ts.output.allocator)
		cast_expr^ = {
			span = hir.span(value),
			expr = value,
			kind = .Conversion,
			to   = dest_type,
			type = dest_type,
			unit = dest_unit,
		}
		value = cast_expr
	}

	assignment := new(hir.Assign_Statement, ts.output.allocator)
	assignment^ = {
		span = full_span,
		dest = dest,
		expr = value,
	}
	return assignment
}

is_writable_here :: proc(
	ts: ^Translation_State,
	expr: hir.Expression,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> bool {
	scope_has_capabilities :: proc(scope: resolver.Scope) -> bool {
		return true // TODO
	}

	switch node in expr {
	case ^hir.Var_Expr:
		#partial switch var in node.references {
		case ^hir.Local_Variable:
			if .Read_Only in var.flags {
				if .Loop_Control in var.flags {
					diagnostics.emit(
						.Invalid_Assign_Destination,
						node.span,
						"loop control variables are not mutable from inner scopes",
					)
				} else {
					diagnostics.emit(
						.Invalid_Assign_Destination,
						node.span,
						"this variable is read-only",
					)
				}
				return false
			}
			return true
		case ^hir.Global_Variable:
			if scope_has_capabilities(scope) {
				return true
			}
			diagnostics.emit(
				.Invalid_Assign_Destination,
				node.span,
				"assigning to %s is not allowed here",
				var.id,
			)
			return false
		case ^hir.Formal_Parameter:
			diagnostics.emit(
				.Invalid_Assign_Destination,
				node.span,
				"function parameters are not mutable",
				var.id,
			)
			return false
		case:
			fmt.panicf(
				"variable expression references something other than a variable: %T %s",
				reflect.get_union_variant(node.references),
				hir.span(node.references),
			)
		}

	case ^hir.Dereference_Expr:
		return true
	case ^hir.Field_Access_Expr:
		if scope_has_capabilities(scope) {
			return is_writable_here(ts, node.base, func, scope)
		} else {
			diagnostics.emit(
				.Invalid_Assign_Destination,
				node.span,
				"assigning to the field %s is not allowed here",
				node.field.id,
			)
		}
	case ^hir.Index_Expr:
		return is_writable_here(ts, node.collection, func, scope)
	case ^hir.Const_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"constant values are not assignable",
		)
		return false
	case ^hir.Enum_Value:
		diagnostics.emit(.Invalid_Assign_Destination, node.span, "enum values are not assignable")
		return false
	case ^hir.Move_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"move expressions are not assignable",
		)
		return false
	case ^hir.Condition_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"conditional expressions are not assignable",
		)
		return false
	case ^hir.Binop_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"binary expressions are not assignable",
		)
		return false
	case ^hir.Unary_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"unary expressions are not assignable",
		)
		return false
	case ^hir.Power_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"power expressions are not assignable",
		)
		return false
	case ^hir.Address_Of_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"address expressions are not assignable",
		)
		return false
	case ^hir.Ptr_Add_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"pointer arithmetic is not assignable",
		)
		return false
	case ^hir.Cast_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"cast expressions are not assignable",
		)
		return false
	case ^hir.Unit_Conversion_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"unit conversions are not assignable",
		)
		return false
	case ^hir.Unit_Reinterpret_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"unit reinterpretations are not assignable",
		)
		return false
	case ^hir.Static_Func_Expr:
		diagnostics.emit(.Invalid_Assign_Destination, node.span, "functions are not assignable")
		return false
	case ^hir.Static_Call_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"static call results are not assignable",
		)
		return false
	case ^hir.Dynamic_Call_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"dynamic call results are not assignable",
		)
		return false
	case ^hir.Intrinsic_Call_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"intrinsic call results are not assignable",
		)
		return false
	case ^hir.Recover_Expr:
		diagnostics.emit(
			.Invalid_Assign_Destination,
			node.span,
			"recover expressions are not assignable",
		)
		return false
	case ^hir.Evaluate_Once:
		return is_writable_here(ts, node.expr, func, scope)
	case hir.Type:
		diag := diagnostics.emit(.Invalid_Assign_Destination, {}, "types are not assignable")
		if is_pointer(node) {
			diagnostics.suggest(
				diag,
				"put the ^ on the right side of the expression if dereference-assignment is desired.",
			)
		}
		return false
	case ^hir.Poison:
		return false
	}

	unreachable()
}

_build_if_stmt :: proc(
	ts: ^Translation_State,
	src: ^ast.If_Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> ^hir.If_Statement {
	cond, cond_ok := build_expr(ts, src.condition, scope, type_hint = hir.Primitive_Type.Boolean)

	// evaluate and typecheck the body of the if and else even if the condition
	// couldn't be evaluated or is otherwise invalid
	// it's not very useful if one bad if suppresses other checks within the block
	body := build_block(ts, src.body, func, scope)

	alt: type_of(hir.If_Statement{}.alt) = nil
	switch alt_src in src.alt {
	case ^ast.Block:
		alt = build_block(ts, alt_src, func, scope)
	case ^ast.If_Statement:
		alt = _build_if_stmt(ts, alt_src, func, scope)
	}

	if !cond_ok || is_poison(cond) {
		// error diagnostic already emitted
		return nil
	}

	cond_type, _, has_value := hir.type_and_unit(cond)
	if !has_value {
		diagnostics.emit(
			.Invalid_Condition,
			ast.span(src.condition),
			"expressions used in conditions must return a value",
		)
		return nil
	}

	if !is_condition(cond_type) {
		diag := diagnostics.emit(
			.Invalid_Condition,
			ast.span(src.condition),
			"condition must be a boolean, optional, or weak pointer",
		)
		diagnostics.note(diag, "the type of this expression is %s", cond_type)
		return nil
	}

	result := new(hir.If_Statement, ts.output.allocator)
	result^ = {
		span      = src.span,
		condition = cond,
		body      = body,
		alt       = alt,
	}

	return result
}

_build_step_loop :: proc(
	ts: ^Translation_State,
	src: ^ast.Step_Loop,
	func: ^resolver.Function,
	outer_scope: resolver.Scope,
) -> ^hir.Loop {
	all_ok := true
	control_scope := resolver.temp_scope(outer_scope)

	// TODO: put label in scope (needs symbol identity for labels)

	init := make([]^hir.Local_Variable, len(src.init), ts.output.allocator)
	for control_var, i in src.init {
		init[i] = _define_local_var(ts, control_var, func, &control_scope, outer_scope)
		all_ok &&= init[i] != nil
	}

	pre_steps := make([]hir.Statement, len(src.pre_steps), ts.output.allocator)
	for step, i in src.pre_steps {
		pre_steps[i] = _simple_stmt(ts, step, func, &control_scope)
		all_ok &&= pre_steps[i] != nil
	}

	post_steps := make([]hir.Statement, len(src.post_steps), ts.output.allocator)
	for step, i in src.post_steps {
		post_steps[i] = _simple_stmt(ts, step, func, &control_scope)
		all_ok &&= post_steps[i] != nil
	}

	condition, cond_ok := build_expr(ts, src.condition, &control_scope)
	cond_type, _, type_ok := hir.type_and_unit(condition)
	all_ok &&= cond_ok && type_ok
	if cond_ok && type_ok && !is_condition(cond_type) {
		diag := diagnostics.emit(
			.Invalid_Condition,
			ast.span(src.condition),
			"condition must be a boolean, optional, or weak pointer",
		)
		diagnostics.note(diag, "the type of this expression is %s", cond_type)
		all_ok = false
	}

	// TODO: the control scope should be treated as immutable from the body
	body := build_block(ts, src.body, func, &control_scope)

	if !all_ok || body == nil {
		return nil
	}

	loop := new(hir.Loop, ts.output.allocator)
	loop^ = {
		span       = src.span,
		label      = src.label,
		init       = init,
		pre_steps  = pre_steps,
		post_steps = post_steps,
		condition  = condition,
		cond_pos   = src.cond_pos,
		body       = body,
	}
	return loop
}

_build_each_loop :: proc(
	ts: ^Translation_State,
	src: ^ast.Each_Loop,
	func: ^resolver.Function,
	outer_scope: resolver.Scope,
) -> ^hir.Loop {
	// TODO: put label in scope (needs symbol identity for labels)

	switch over in src.over {
	case ast.Expression:
		over_span := ast.span(over)
		collection, eval_ok := build_expr(ts, over, outer_scope)
		coll_type, coll_unit, coll_ok := hir.type_and_unit(collection)

		if !eval_ok || !coll_ok {
			diagnostics.emit(.Invalid_Loop_Range, over_span, "cannot loop over invalid expression")
			return nil
		}

		_emit_not_iterable :: proc(ts: ^Translation_State, span: common.Span, type: hir.Type) {
			diagnostics.emit(.Invalid_Loop_Range, span, "type %s is not iterable", type)
		}

		#partial switch ct in underlying_type(coll_type) {
		case hir.Primitive_Type:
			#partial switch ct {
			case .Int,
			     .Int128,
			     .Int64,
			     .Int32,
			     .Int16,
			     .Int8,
			     .UInt128,
			     .UInt64,
			     .UInt32,
			     .UInt16,
			     .UInt8,
			     .Byte:
				return _build_range_loop(
					ts,
					src,
					func,
					outer_scope,
					range_span = over_span,
					start = {
						Comptime_Value {
							value = exact.RAT_ZERO,
							type = Flexible_Type{affinity = .Integer},
							unit = hir.Indeterminate_Unit.Flexible,
						},
						common.collapse_span(over_span),
					},
					end = {collection, over_span},
				)
			case .String:
			case:
				_emit_not_iterable(ts, over_span, coll_type)
				return nil
			}

		case ^hir.View_Type:
			if ct.dimensions != 1 {
				diagnostics.emit(
					.Not_Implemented,
					over_span,
					"TODO (multi-dimensional views ∙ nested iteration): loop %s in %s",
					src.value.id,
					coll_type,
				)
				return nil
			}

		case ^hir.Fixed_Array_Type:
		case ^hir.Dynamic_Array_Type:
		case ^hir.Map_Type:
			diagnostics.emit(
				.Not_Implemented,
				over_span,
				"TODO: loop %s in %s",
				src.value.id,
				coll_type,
			)
			return nil
		case:
			_emit_not_iterable(ts, over_span, coll_type)
			return nil
		}

		return _build_iterable_loop(ts, src, func, outer_scope, over_span, collection)

	case ^ast.Range_Expr:
		start := evaluate(ts, over.start, outer_scope)
		end := evaluate(ts, over.end, outer_scope)

		step: Maybe(_Range_Arg)
		if over.by != nil {
			step = {evaluate(ts, over.by, outer_scope), ast.span(over.by)}
		}

		return _build_range_loop(
			ts,
			src,
			func,
			outer_scope,
			range_span = over.span,
			start = {start, ast.span(over.start)},
			end = {end, ast.span(over.end)},
			step = step,
			inclusive = over.inclusive,
		)
	}

	unreachable()
}

_synthesize_loop_control_var :: proc(
	ts: ^Translation_State,
	name: Maybe(common.Name),
	value: hir.Expression,
	func: ^resolver.Function,
	control_scope: ^resolver.Lexical_Scope,
) -> ^hir.Local_Variable {
	type, unit, ok := hir.type_and_unit(value)
	assert(ok, "control var does not have a type")

	symbol := resolver.new_symbol(
		ts.symbol_resolver,
		resolver.Local_Variable,
		name.?.id if name != nil else "<anonymous>",
	)
	symbol.state = .Done
	symbol.defined_in = func.defined_in

	if n, ok := name.?; ok {
		resolver.define_local(
			control_scope,
			n,
			symbol,
			warn_shadowing = {} if name == nil else {.Builtins, .Outer_Scopes},
		)
	}

	var := new(hir.Local_Variable, ts.output.allocator)
	var^ = {
		span  = name.?.span if name != nil else hir.span(value),
		id    = symbol.id,
		name  = name.? or_else {id = "<anonymous>"},
		expr  = value,
		type  = type,
		unit  = unit,
		flags = {.Read_Only, .Non_Addressible, .Loop_Control},
	}
	symbol.hir = var
	return var
}

_Range_Arg :: struct {
	value: Eval_Result,
	span:  common.Span,
}
_build_range_loop :: proc(
	ts: ^Translation_State,
	src: ^ast.Each_Loop,
	func: ^resolver.Function,
	outer_scope: resolver.Scope,
	range_span: common.Span,
	start, end: _Range_Arg,
	step: Maybe(_Range_Arg) = nil,
	inclusive: bool = false,
) -> ^hir.Loop {
	if src.index != nil {
		diagnostics.emit(
			.Invalid_Loop_Control_Variable,
			src.index.?.span,
			"index loop variables are not valid for range loops",
		)
	}

	control_scope := resolver.temp_scope(outer_scope)

	init := make([dynamic]^hir.Local_Variable, 0, 3, ts.output.allocator)
	post_steps := make([dynamic]hir.Statement, ts.output.allocator)

	by :=
		step.? or_else {
			value = Comptime_Value {
				value = exact.RAT_ONE,
				type = Flexible_Type{affinity = .Integer},
				unit = hir.Indeterminate_Unit.Flexible,
			},
		}

	start_type, start_unit, start_ok := _type_and_unit(start.value)
	end_type, end_unit, end_ok := _type_and_unit(end.value)
	by_type, by_unit, by_ok := _type_and_unit(by.value)

	assert(start_ok && end_ok && by_ok)

	common_type, coerce_ok := coerce(start_type, end_type)

	if !coerce_ok {
		diag := diagnostics.emit(
			.Invalid_Loop_Range,
			range_span,
			"loop range start and end types do not match",
		)
		diagnostics.note(
			diag,
			"the start has type %s and the end has type %s",
			start_type,
			end_type,
		)
		return nil
	}

	common_type, coerce_ok = coerce(common_type, by_type)

	if !coerce_ok {
		diag := diagnostics.emit(
			.Invalid_Loop_Range,
			range_span,
			"loop range interval type does not match the start and end types",
		)
		diagnostics.note(
			diag,
			"the range has type %s and the interval has type %s",
			common_type,
			by_type,
		)
		return nil
	}

	counter_type, infer_ok := infer_type(common_type, range_span)
	#partial switch concrete in underlying_type(counter_type) {
	case hir.Primitive_Type:
		#partial switch concrete {
		case .Int,
		     .Int128,
		     .Int64,
		     .Int32,
		     .Int16,
		     .Int8,
		     .UInt128,
		     .UInt64,
		     .UInt32,
		     .UInt16,
		     .UInt8,
		     .Rune,
		     .Byte:
		//intentionally blank; ok
		case .Real64, .Real32, .Real16:
			if step == nil {
				diagnostics.emit(
					.Invalid_Loop_Range,
					start.span,
					"Reals are only allowed in loop ranges if given explicit intervals",
				)
				return nil
			}
		case:
			diag := diagnostics.emit(
				.Invalid_Loop_Range,
				start.span,
				"%s is not a valid type for loop ranges",
			)
			diagnostics.suggest(
				diag,
				"use an integer, Rune, Byte; or Real or Decimal values with an explicitly given interval",
			)
			return nil
		}
	case hir.Fixed_Decimal:
		if step == nil {
			diagnostics.emit(
				.Invalid_Loop_Range,
				start.span,
				"Decimal types are only allowed in loop ranges if given explicit intervals",
			)
			return nil
		}
	case:
		diag := diagnostics.emit(
			.Invalid_Loop_Range,
			start.span,
			"%s is not a valid type for loop ranges",
		)
		diagnostics.suggest(
			diag,
			"use an integer, Rune, Byte; or Real or Decimal values with an explicitly given interval",
		)
		return nil
	}

	if !_units_equal(start_unit, end_unit) {
		if _unit_is_flexible(start_unit) {
			start_unit = end_unit
		} else if _unit_is_flexible(end_unit) {
			end_unit = start_unit
		} else {
			diag := diagnostics.emit(
				.Invalid_Loop_Range,
				range_span,
				"loop range start and end units do not match",
			)
			diagnostics.note(
				diag,
				"the start has unit '%s' and the end has unit '%s'",
				start_unit,
				end_unit,
			)
			return nil
		}
	}

	if !_units_equal(start_unit, by_unit) {
		if _unit_is_flexible(by_unit) {
			by_unit = start_unit
		} else {
			diag := diagnostics.emit(
				.Invalid_Loop_Range,
				range_span,
				"loop range range and interval units do not match",
			)
			diagnostics.note(
				diag,
				"the range unit '%s' and the interval has unit '%s'",
				start_unit,
				by_unit,
			)
			return nil
		}
	}

	counter, counter_ok := materialize_expression(ts, start.value, start.span, counter_type)
	counter_decl := _synthesize_loop_control_var(ts, src.value, counter, func, &control_scope)

	append(&init, counter_decl)

	counter_var := new(hir.Var_Expr, ts.output.allocator)
	counter_var^ = {
		references = counter_decl,
		span       = counter_decl.span,
		type       = counter_decl.type,
		unit       = counter_decl.unit,
	}

	end_expr, interval: hir.Expression

	#partial switch end_ct in end.value {
	case Comptime_Value:
		ok: bool
		end_expr, ok = materialize_value(ts, end_ct, end.span, counter_type)
		if !ok {
			return nil
		}
	case hir.Expression:
		#partial switch end_concrete in end_ct {
		case ^hir.Var_Expr, ^hir.Const_Expr:
			end_expr = end_ct
		case:
			end_decl := _synthesize_loop_control_var(ts, nil, end_ct, func, &control_scope)
			append(&init, end_decl)

			end_var := new(hir.Var_Expr, ts.output.allocator)
			end_var^ = {
				references = end_decl,
				span       = end_decl.span,
				type       = end_decl.type,
				unit       = end_decl.unit,
			}
			end_expr = end_var
		}
	case:
		unreachable()
	}

	#partial switch by_ct in by.value {
	case Comptime_Value:
		ok: bool
		interval, ok = materialize_value(ts, by_ct, by.span, counter_type)
		if !ok {
			return nil
		}
	case hir.Expression:
		by, by_ok := materialize_expression(ts, by.value, by.span, counter_type)
		by_decl := _synthesize_loop_control_var(ts, nil, by, func, &control_scope)
		append(&init, by_decl)

		by_var := new(hir.Var_Expr, ts.output.allocator)
		by_var^ = {
			references = by_decl,
			span       = by_decl.span,
			type       = by_decl.type,
			unit       = by_decl.unit,
		}
		interval = by_var
	case:
		unreachable()
	}

	cmp := new(hir.Binop_Expr, ts.output.allocator)
	cmp^ = {
		op   = .Less_Equal if inclusive else .Less,
		span = common.merge_spans(src.value.span, end.span),
		lhs  = counter_var,
		rhs  = end_expr,
		type = hir.Primitive_Type.Boolean,
		unit = hir.Indeterminate_Unit.No_Unit,
	}

	increment := new(hir.Binop_Expr, ts.output.allocator)
	increment^ = {
		op   = .Add,
		span = src.value.span,
		lhs  = counter_var,
		rhs  = interval,
		type = counter_type,
		unit = start_unit,
	}
	iteration := new(hir.Assign_Statement, ts.output.allocator)
	iteration^ = {
		span = src.value.span,
		dest = counter_var,
		expr = increment,
	}
	append(&post_steps, iteration)

	body := build_block(ts, src.body, func, &control_scope)

	loop := new(hir.Loop, ts.output.allocator)
	loop^ = {
		span       = src.span,
		label      = src.label,
		init       = init[:],
		post_steps = post_steps[:],
		condition  = cmp,
		cond_pos   = .Before,
		body       = body,
	}
	return loop
}

_build_iterable_loop :: proc(
	ts: ^Translation_State,
	src: ^ast.Each_Loop,
	func: ^resolver.Function,
	outer_scope: resolver.Scope,
	range_span: common.Span,
	iterable: hir.Expression,
) -> ^hir.Loop {
	control_scope := resolver.temp_scope(outer_scope)

	init := make([dynamic]^hir.Local_Variable, 0, 3, ts.output.allocator)
	post_steps := make([dynamic]hir.Statement, ts.output.allocator)
	body_prefix := make([dynamic]hir.Statement, ts.output.allocator)

	iterable_decl := _synthesize_loop_control_var(ts, nil, iterable, func, &control_scope)
	append(&init, iterable_decl)

	iterable_var := new(hir.Var_Expr, ts.output.allocator)
	iterable_var^ = {
		references = iterable_decl,
		span       = iterable_decl.span,
		type       = iterable_decl.type,
		unit       = iterable_decl.unit,
	}

	index_decl := _synthesize_loop_control_var(
		ts,
		src.index,
		materialize_primitive(ts, int(0), common.collapse_span(range_span)),
		func,
		&control_scope,
	)
	append(&init, index_decl)

	index_var := new(hir.Var_Expr, ts.output.allocator)
	index_var^ = {
		references = index_decl,
		span       = index_decl.span,
		type       = index_decl.type,
		unit       = index_decl.unit,
	}

	end_expr: hir.Expression
	#partial switch end_ct in _eval_len(ts, hir.Expression(iterable_var), range_span, range_span) {
	case Comptime_Value:
		ok: bool
		end_expr, ok = materialize_value(ts, end_ct, range_span, hir.Primitive_Type.Int)
		if !ok {
			return nil
		}
	case hir.Expression:
		#partial switch end_concrete in end_ct {
		case ^hir.Var_Expr, ^hir.Const_Expr:
			end_expr = end_ct
		case:
			end_decl := _synthesize_loop_control_var(ts, nil, end_ct, func, &control_scope)
			append(&init, end_decl)

			end_var := new(hir.Var_Expr, ts.output.allocator)
			end_var^ = {
				references = end_decl,
				span       = end_decl.span,
				type       = end_decl.type,
				unit       = end_decl.unit,
			}
			end_expr = end_var
		}
	case:
		unreachable()
	}

	interval, interval_ok := materialize_value(
		ts,
		Comptime_Value {
			value = exact.RAT_ONE,
			type = hir.Type(hir.Primitive_Type.Int),
			unit = hir.Indeterminate_Unit.No_Unit,
		},
		common.collapse_span_to_end(range_span),
		hir.Primitive_Type.Int,
	)
	assert(interval_ok)

	cmp := new(hir.Binop_Expr, ts.output.allocator)
	cmp^ = {
		op   = .Less,
		span = range_span,
		lhs  = index_var,
		rhs  = end_expr,
		type = hir.Primitive_Type.Boolean,
		unit = hir.Indeterminate_Unit.No_Unit,
	}

	increment := new(hir.Binop_Expr, ts.output.allocator)
	increment^ = {
		op   = .Add,
		span = src.value.span,
		lhs  = index_var,
		rhs  = interval,
		type = hir.Primitive_Type.Int,
		unit = hir.Indeterminate_Unit.No_Unit,
	}
	iteration := new(hir.Assign_Statement, ts.output.allocator)
	iteration^ = {
		span = src.value.span,
		dest = index_var,
		expr = increment,
	}
	append(&post_steps, iteration)

	get_element := new(hir.Index_Expr, ts.output.allocator)
	get_element^ = {
		span       = src.value.span,
		collection = iterable_var,
		args       = slice.clone(
			[]hir.Index_Argument{hir.Expression(index_var)},
			ts.output.allocator,
		),
		type       = elem_type(iterable_decl.type),
		unit       = iterable_decl.unit,
	}
	append(
		&body_prefix,
		_synthesize_loop_control_var(ts, src.value, get_element, func, &control_scope),
	)

	body := build_block(ts, src.body, func, &control_scope, body_prefix[:])

	loop := new(hir.Loop, ts.output.allocator)
	loop^ = {
		span       = src.span,
		label      = src.label,
		init       = init[:],
		post_steps = post_steps[:],
		condition  = cmp,
		cond_pos   = .Before,
		body       = body,
	}
	return loop
}

_build_return :: proc(
	ts: ^Translation_State,
	stmt: ^ast.Return_Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> ^hir.Return_Statement {
	expected := func.hir.ret
	value: hir.Expression
	type: hir.Type
	unit: hir.Realized_Unit
	has_value := false
	if stmt.value != nil {
		built, ok := build_expr(ts, stmt.value, scope, func.hir.ret.type)
		if _, is_poison := built.(^hir.Poison); !ok || is_poison {
			return nil
		}
		value = built
		type, _, has_value = hir.type_and_unit(built)
		if !has_value {
			diagnostics.emit(
				.Invalid_Nullary_Expression,
				ast.span(stmt.value),
				"this expression does not return a value",
			)
			return nil
		}
	}

	if has_value != (expected != nil) {
		diagnostics.emit(
			.Return_Arity_Mismatch,
			stmt.span,
			"return statement %s a value, but the func '%s' %s a value",
			"produces" if has_value else "does not produce",
			func.name,
			"returns" if expected != nil else "does not return",
		)
		return nil
	}

	if has_value && !_type_implicitly_converts(expected.type, type) {
		diagnostics.emit(
			.Return_Type_Mismatch,
			ast.span(stmt.value),
			"this function should return a %s, this expression is a %s",
			expected.type,
			type,
		)
	}

	ret := new(hir.Return_Statement, ts.output.allocator)
	ret^ = {
		span  = stmt.span,
		value = value,
	}

	return ret
}

_build_fail :: proc(
	ts: ^Translation_State,
	stmt: ^ast.Fail_Statement,
	func: ^resolver.Function,
	scope: resolver.Scope,
) -> ^hir.Fail_Statement {
	fallible := .Fallible in func.hir.flags
	if !fallible {
		diagnostics.emit(
			.Failed_Infallible_Function,
			stmt.span,
			"fail statement not allowed here; func '%s' is infallible",
			func.name,
		)
		return nil
	}
	value: hir.Expression
	type: hir.Type
	unit: hir.Realized_Unit
	has_value := false
	if stmt.value != nil {
		built, ok := build_expr(ts, stmt.value, scope, func.hir.err)
		if _, is_poison := built.(^hir.Poison); !ok || is_poison {
			return nil
		}
		value = built
		type, _, has_value = hir.type_and_unit(built)
		if !has_value {
			diagnostics.emit(
				.Invalid_Nullary_Expression,
				ast.span(stmt.value),
				"this expression does not return a value",
			)
			return nil
		}
	}

	if has_value != (func.hir.err != nil) {
		diagnostics.emit(
			.Fail_Arity_Mismatch,
			stmt.span,
			"fail statement %s a value, but the func '%s' %s a value",
			"produces" if has_value else "does not produce",
			func.name,
			"fails with" if (func.hir.err != nil) else "does not fail with",
		)
		return nil
	}

	if has_value && !_type_implicitly_converts(func.hir.err, type) {
		diagnostics.emit(
			.Fail_Type_Mismatch,
			ast.span(stmt.value),
			"this function should return a %s, this expression is a %s",
			func.hir.err,
			type,
		)
	}

	fail := new(hir.Fail_Statement, ts.output.allocator)
	fail^ = {
		span  = stmt.span,
		value = value,
	}

	return fail
}
