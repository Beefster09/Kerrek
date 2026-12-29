package lowering

import "core:fmt"
import "core:log"
import "core:slice"

import "../../common"
import "../analysis"
import "../hir"
import "../mir"

// FIXME: make temp/local/param indexes start at *1* so that zero variable references
//        can be caught and panicked

Func_Builder :: struct {
	ctx:              ^Translation_Context,
	next_temp:        mir.Temp_Index,
	locals:           [dynamic]mir.Local_Var_Def,
	vars_by_sym_id:   map[common.Symbol_ID]mir.Local_Var,
	params_by_sym_id: map[common.Symbol_ID]mir.Parameter,
	once_results:     map[hir.Evaluate_Once_Key]mir.Operand,
	blocks:           [dynamic]WIP_Block,
	current_block_id: mir.Block_ID,
	labels:           [dynamic]Label_Info,
	next_order_key:   u64,
}

WIP_Block :: struct {
	idx:       mir.Block_ID,
	ops:       [dynamic]mir.Instruction,
	end:       mir.Terminator,
	order_key: u64,
}

Label_Info :: struct {
	name:            common.Identifier,
	break_target:    mir.Block_ID,
	continue_target: mir.Block_ID,
}

lower_func :: proc(ctx: ^Translation_Context, fn: ^hir.Func_Definition) -> mir.Function {
	fb := Func_Builder {
		ctx              = ctx,
		next_temp        = 1,
		locals           = make([dynamic]mir.Local_Var_Def, ctx.allocator),
		vars_by_sym_id   = make(map[common.Symbol_ID]mir.Local_Var, context.temp_allocator),
		params_by_sym_id = make(map[common.Symbol_ID]mir.Parameter, context.temp_allocator),
		once_results     = make(map[hir.Evaluate_Once_Key]mir.Operand, context.temp_allocator),
		blocks           = make([dynamic]WIP_Block, context.temp_allocator),
		next_order_key   = 1,
	}

	params := make([]mir.Parameter_Def, len(fn.params), ctx.allocator)
	for param, i in fn.params {
		index := mir.Parameter_Index(i)
		params[i] = {
			span  = param.span,
			index = index,
			name  = param.name.id,
			type  = lower_type(ctx, param.type),
		}
		fb.params_by_sym_id[param.id] = {
			index = index,
		}
	}

	_lower_block(&fb, fn.body)
	if fb.blocks[fb.current_block_id].end == nil {
		_end_block(&fb, mir.Return{})
	}

	slice.sort_by_cmp(fb.blocks[:], proc(a, b: WIP_Block) -> slice.Ordering {
		if a.order_key < b.order_key {
			return .Less
		} else if a.order_key > b.order_key {
			return .Greater
		}

		if a.idx < b.idx {
			return .Less
		} else if a.idx > b.idx {
			return .Greater
		}

		return .Equal
	})

	blocks := make([]mir.Block, len(fb.blocks), ctx.allocator)
	for block, i in fb.blocks {
		blocks[i] = {
			id  = block.idx,
			ops = block.ops[:],
			end = block.end,
		}
	}

	ret: mir.Type
	if fn.ret != nil {
		ret = lower_type(ctx, fn.ret.type)
	}

	err: mir.Type
	if fn.err != nil {
		err = lower_type(ctx, fn.err)
	}

	return {
		id = fn.id,
		name = fn.name.id,
		params = params,
		ret = ret,
		err = err,
		flags = fn.flags,
		locals = fb.locals[:],
		blocks = blocks,
	}
}

_new_tmp :: proc(fb: ^Func_Builder, type: hir.Type) -> (write: mir.New_Temp, read: mir.Temp) {
	tmp := mir.New_Temp {
		id   = fb.next_temp,
		type = lower_type(fb.ctx, type),
	}
	fb.next_temp += 1
	return tmp, mir.Temp{tmp.id}
}

_intermediate :: proc(fb: ^Func_Builder, type: hir.Type, of: mir.Operand) -> mir.Temp {
	tmp_w, tmp := _new_tmp(fb, type)
	_append_ops(fb, mir.Set{dest = tmp_w, value = of})
	return tmp
}

_new_mut_tmp :: proc(fb: ^Func_Builder, type: hir.Type) -> mir.Local_Var {
	var_idx := mir.Local_Var_Index(len(fb.locals))
	append(
		&fb.locals,
		mir.Local_Var_Def{id = var_idx, name = "tmp", type = lower_type(fb.ctx, type)},
	)
	var := mir.Local_Var {
		id = var_idx,
	}
	return var
}

_new_var :: proc(fb: ^Func_Builder, decl: ^hir.Local_Variable) -> mir.Local_Var {
	var_idx := mir.Local_Var_Index(len(fb.locals))
	append(
		&fb.locals,
		mir.Local_Var_Def {
			span = decl.name.span,
			id = var_idx,
			name = decl.name.id,
			type = lower_type(fb.ctx, decl.type),
		},
	)
	var := mir.Local_Var {
		id = var_idx,
	}
	fb.vars_by_sym_id[decl.id] = var
	return var
}

_new_block :: proc(fb: ^Func_Builder, order_next := true) -> mir.Block_ID {
	block_id := mir.Block_ID(len(fb.blocks))
	append(
		&fb.blocks,
		WIP_Block {
			idx = block_id,
			ops = make([dynamic]mir.Instruction, allocator = fb.ctx.allocator),
		},
	)
	if order_next {
		fb.blocks[block_id].order_key = fb.next_order_key
		fb.next_order_key += 1
	}
	return block_id
}

_append_block :: proc(fb: ^Func_Builder, block_id: mir.Block_ID) {
	assert(fb.blocks[block_id].order_key == 0, "block order already assigned")
	fb.blocks[block_id].order_key = fb.next_order_key
	fb.next_order_key += 1
}

_append_ops :: proc(fb: ^Func_Builder, ops: ..mir.Instruction, to_block: mir.Block_ID = -1) {
	i := to_block if to_block >= 0 else fb.current_block_id
	assert(
		fb.blocks[i].end == nil,
		"attempted to append instructions to a block that has already been terminated",
	)
	append(&fb.blocks[i].ops, ..ops)
}

_end_block :: proc(fb: ^Func_Builder, end: mir.Terminator, to_block: mir.Block_ID = -1) {
	i := to_block if to_block >= 0 else fb.current_block_id
	assert(fb.blocks[i].end == nil, "attempted to end a block that has already been terminated")
	fb.blocks[i].end = end
}

_lower_block :: proc(
	fb: ^Func_Builder,
	src: ^hir.Block,
) -> (
	first_block, last_block: mir.Block_ID,
) {
	first_block = _new_block(fb)
	fb.current_block_id = first_block
	// TODO: defers, pointer escape analysis

	for stmt in src.body {
		if fb.ctx.debug {
			_append_ops(fb, mir.Debug_Marker{hir.span(stmt)})
		}

		switch stmt in stmt {
		case ^hir.If_Statement:
			_lower_if_stmt(fb, stmt)

		case ^hir.Loop:
			_lower_loop(fb, stmt)

		case ^hir.Local_Variable:
			var := _new_var(fb, stmt)
			if stmt.expr != nil {
				if analysis.is_static_zero(stmt.expr) {
					_append_ops(fb, mir.Clear{dest = var})
				} else {
					_append_ops(fb, mir.Set{dest = var, value = _lower_expression(fb, stmt.expr)})
				}
			}
		case ^hir.Assign_Statement:
			_lower_assign(fb, stmt)

		case ^hir.Return_Statement:
			result: mir.Operand
			if stmt.value != nil {
				result = _lower_expression(fb, stmt.value)
			}
			last_block = fb.current_block_id
			_end_block(fb, mir.Return{value = result})
			return

		case ^hir.Fail_Statement:
			result: mir.Operand
			if stmt.value != nil {
				result = _lower_expression(fb, stmt.value)
			}
			last_block = fb.current_block_id
			_end_block(fb, mir.Fail{err = result})
			return

		case ^hir.Expr_Statement:
			_lower_expression(fb, stmt.expr)

		case ^hir.Block:
			_lower_block(fb, stmt)

		case ^hir.Poison:
			unreachable()
		}
	}

	last_block = fb.current_block_id
	return
}

_lower_if_stmt :: proc(fb: ^Func_Builder, stmt: ^hir.If_Statement) -> (after_block: mir.Block_ID) {
	before := fb.current_block_id
	true_start, true_end := _lower_block(fb, stmt.body)
	false_start, false_end: mir.Block_ID
	after := _new_block(fb, order_next = false)

	switch alt in stmt.alt {
	case ^hir.Block:
		false_start, false_end = _lower_block(fb, alt)
	case ^hir.If_Statement:
		false_start = _new_block(fb)
		fb.current_block_id = false_start
		false_end = _lower_if_stmt(fb, alt)
	case nil:
		false_start = after
		false_end = after
	case:
		unreachable()
	}

	fb.current_block_id = before
	_lower_condition(fb, stmt.condition, true_start, false_start)

	if fb.blocks[true_end].end == nil {
		_end_block(fb, mir.Jump{after}, true_end)
	}
	if false_end != after && fb.blocks[false_end].end == nil {
		_end_block(fb, mir.Jump{after}, false_end)
	}

	_append_block(fb, after)
	fb.current_block_id = after
	return after
}

_lower_loop :: proc(fb: ^Func_Builder, loop: ^hir.Loop) -> (after_block: mir.Block_ID) {
	for var_decl in loop.init {
		var := _new_var(fb, var_decl)
		if var_decl.expr != nil {
			_append_ops(fb, mir.Set{dest = var, value = _lower_expression(fb, var_decl.expr)})
		}
	}
	init_end := fb.current_block_id

	pre_steps_block := hir.Block {
		body = loop.pre_steps,
	}
	pre_start, pre_end := _lower_block(fb, &pre_steps_block)

	_end_block(fb, mir.Jump{pre_start}, init_end)

	post_steps_block := hir.Block {
		body = loop.post_steps,
	}
	post_start, post_end := _lower_block(fb, &post_steps_block)

	body_start, body_end := _lower_block(fb, loop.body)

	after := _new_block(fb, order_next = false)
	_end_block(fb, mir.Jump{post_start}, body_end)

	label: common.Identifier
	if l, ok := loop.label.?; ok {
		label = l.id
	}
	append(
		&fb.labels,
		Label_Info{name = label, break_target = after, continue_target = post_start},
	)

	switch loop.cond_pos {
	case .Before:
		fb.current_block_id = pre_end
		_lower_condition(fb, loop.condition, body_start, after)
		_end_block(fb, mir.Jump{pre_start}, post_end)
	case .After:
		_end_block(fb, mir.Jump{body_start}, pre_end)
		fb.current_block_id = post_end
		_lower_condition(fb, loop.condition, pre_start, after)
	case .Unconditional:
		_end_block(fb, mir.Jump{body_start}, pre_end)
		_end_block(fb, mir.Jump{pre_start}, post_end)
	}


	_append_block(fb, after)
	fb.current_block_id = after
	return after
}

_lower_assign :: proc(fb: ^Func_Builder, stmt: ^hir.Assign_Statement) {
	dest_ro := _lower_expression(fb, stmt.dest)
	dest: mir.Writable
	switch x in dest_ro {
	case mir.Constant:
		panic("cannot convert Constant to address operand")
	case mir.Temp:
		log.errorf("wtf? found a raw temporary in the lhs of an assignment")
		type, _, ok := hir.type_and_unit(stmt.expr)
		dest, _ = _new_tmp(fb, type)
	case mir.Local_Var:
		dest = x
	case mir.Global_Var:
		dest = x
	case mir.Parameter:
		panic("parameters are not writable")
	case mir.Place:
		dest = x
	}

	if analysis.is_static_zero(stmt.expr) {
		_append_ops(fb, mir.Clear{dest = dest})
	} else {
		_append_ops(fb, mir.Set{dest = dest, value = _lower_expression(fb, stmt.expr)})
	}
}
