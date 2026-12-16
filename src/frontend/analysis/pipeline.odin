package analysis

import "base:runtime"
import "core:mem"

import "../../common"
import "../diagnostics"
import "../hir"
import "../resolver"
import "../units"


Translation_Error :: enum {
	OK,
	Semantic_Analysis_Failed,
	Leftover_Poison,
}


// build_hir runs the semantic-analysis passes and freezes their accumulated
// declarations into output. The caller owns output and its arena.
build_hir :: proc(
	res: ^resolver.Resolver,
	entry_package: ^resolver.Package,
) -> (
	output: ^hir.Module,
	ret_err: Translation_Error,
) {
	assert(res != nil)
	assert(entry_package != nil)

	prev := units.push_name_getter(
		res,
		proc(res: ^resolver.Resolver, id: resolver.Symbol_ID) -> (string, bool) {
			if base_unit, ok := res.units_by_id[id]; ok {
				return string(base_unit.name), true
			}
			return "", false
		},
	)
	defer units.pop_name_getter(prev)

	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&arena)

	tu := new(hir.Module)
	hir.init(tu)
	defer if ret_err != .OK {
		hir.destroy(tu)
		free(tu)
	}

	ts: Translation_State
	_init_state(&ts, res, entry_package, tu)
	defer _destroy_state(&ts)

	top_ok := process_toplevel_items(&ts)

	units.freeze_conversion_graph(&ts.unit_conversions)

	bodies_ok := true
	for pending_func in ts.pending_bodies {
		err := build_function_body(&ts, pending_func.func, pending_func.root_scope)
		bodies_ok &&= err == .OK
		free_all(context.temp_allocator)
	}
	if !(top_ok && bodies_ok) {
		return nil, .Semantic_Analysis_Failed
	}

	if _is_poisoned_anywhere(&ts) {
		return nil, .Leftover_Poison
	}
	_commit_hir_items(&ts)

	return tu, .OK
}


Translation_State :: struct {
	symbol_resolver:  ^resolver.Resolver,
	entry_package:    ^resolver.Package,
	output:           ^hir.Module,
	hir_items:        HIR_Accumulator,
	pending_bodies:   [dynamic]Pending_Function_Body,
	processing_stack: [dynamic]resolver.Symbol, // used to detect and emit diagnostics for dependency cycles
	unit_conversions: units.Conversion_Graph,
	scratch_arena:    mem.Dynamic_Arena,
	allocator:        runtime.Allocator,
}

HIR_Accumulator :: struct {
	types:        [dynamic]hir.Type_Definition,
	funcs:        [dynamic]^hir.Func_Definition,
	variables:    [dynamic]^hir.Global_Variable,
	units:        [dynamic]^hir.Base_Unit,
	capabilities: [dynamic]^hir.Capability,
	annotations:  [dynamic]^hir.Annotation_Def,
}

Pending_Function_Body :: struct {
	func:       ^resolver.Function,
	root_scope: ^resolver.Lexical_Scope,
}


_init_state :: proc(
	state: ^Translation_State,
	res: ^resolver.Resolver,
	entry_package: ^resolver.Package,
	output: ^hir.Module,
) {
	assert(state != nil)
	assert(res != nil)
	assert(entry_package != nil)
	assert(output != nil)

	state.symbol_resolver = res
	state.entry_package = entry_package
	state.output = output
	state.hir_items.types = make([dynamic]hir.Type_Definition, output.allocator)
	state.hir_items.funcs = make([dynamic]^hir.Func_Definition, output.allocator)
	state.hir_items.variables = make([dynamic]^hir.Global_Variable, output.allocator)
	state.hir_items.units = make([dynamic]^hir.Base_Unit, output.allocator)
	state.hir_items.capabilities = make([dynamic]^hir.Capability, output.allocator)
	state.hir_items.annotations = make([dynamic]^hir.Annotation_Def, output.allocator)

	mem.dynamic_arena_init(&state.scratch_arena)
	state.allocator = mem.dynamic_arena_allocator(&state.scratch_arena)
	{
		context.allocator = state.allocator
		units.init_conversions(&state.unit_conversions)
		state.pending_bodies = make([dynamic]Pending_Function_Body, state.allocator)
	}
}

_destroy_state :: proc(ts: ^Translation_State) {
	if ts == nil {
		return
	}
	units.destroy_conversions(&ts.unit_conversions)
	mem.dynamic_arena_destroy(&ts.scratch_arena)
	ts^ = {}
}

_is_poisoned_anywhere :: proc(ts: ^Translation_State) -> bool {
	assert(ts != nil)

	for typ in ts.hir_items.types {
		switch node in typ {
		case ^hir.Struct_Type:
			if _poisoned_parameters(node.params) {return true}
			for field in node.fields {
				if _poisoned_annotations(field.annotations) ||
				   field.requires != nil && _poisoned_capability(field.requires^) {
					return true
				}
			}
			if _poisoned_annotations(node.annotations) ||
			   node.construct_requires != nil && _poisoned_capability(node.construct_requires^) {
				return true
			}
		case ^hir.Interface:
			if _poisoned_annotations(node.annotations) {
				return true
			}
			for item in node.methods {
				switch method in item {
				case ^hir.Interface_Method:
					if _poisoned_parameters(method.params) ||
					   method.requires != nil &&
						   _poisoned_capability(method.requires^) {return true}
				case ^hir.Sub_Interface:
				}
			}
		case ^hir.Enum_Type:
			if _poisoned_annotations(node.annotations) {return true}
		case ^hir.Distinct_Type:
			if _poisoned_annotations(node.annotations) {return true}
		}
	}
	for variable in ts.hir_items.variables {
		if _poisoned_expression(variable.expr) ||
		   _poisoned_annotations(variable.annotations) {return true}
	}
	for capability in ts.hir_items.capabilities {
		if _poisoned_annotations(capability.annotations) {return true}
	}
	for annotation in ts.hir_items.annotations {
		if _poisoned_annotations(annotation.annotations) {return true}
	}
	for function in ts.hir_items.funcs {
		if _poisoned_parameters(function.params) ||
		   _poisoned_annotations(function.annotations) ||
		   _poisoned_capability(function.requires) ||
		   _poisoned_block(function.body) {
			return true
		}
	}
	return false
}

_poisoned_parameters :: proc(params: []^hir.Formal_Parameter) -> bool {
	for param in params {
		if param.default != nil &&
		   _poisoned_expression(hir.Expression(param.default)) {return true}
	}
	return false
}

_poisoned_annotations :: proc(annotations: []^hir.Annotation) -> bool {
	for annotation in annotations {
		for arg in annotation.args {
			if _poisoned_expression(arg.expr) {return true}
		}
	}
	return false
}

_poisoned_capability :: proc(capability: hir.Capability_Expression) -> bool {
	switch node in capability {
	case ^hir.Capability:
		return _poisoned_annotations(node.annotations)
	case ^hir.Capability_All_Of:
		for sub in node.subs {
			if _poisoned_capability(sub) {return true}
		}
	case ^hir.Capability_Any_Of:
		for sub in node.subs {
			if _poisoned_capability(sub) {return true}
		}
	}
	return false
}

_poisoned_expression :: proc(expr: hir.Expression) -> bool {
	switch node in expr {
	case ^hir.Poison:
		when ODIN_DEBUG {diagnostics.emit(
				.Leftover_Poison,
				node.span,
				"poison node remains in HIR",
			)}
		return true
	case ^hir.Field_Access_Expr:
		return _poisoned_expression(node.base)
	case ^hir.Enum_Value:
		return _poisoned_expression(node.payload)
	case ^hir.Move_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Condition_Expr:
		return(
			_poisoned_expression(node.condition) ||
			_poisoned_expression(node.if_true) ||
			_poisoned_expression(node.if_false) \
		)
	case ^hir.Binop_Expr:
		return _poisoned_expression(node.lhs) || _poisoned_expression(node.rhs)
	case ^hir.Unary_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Power_Expr:
		return _poisoned_expression(node.base)
	case ^hir.Address_Of_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Dereference_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Ptr_Add_Expr:
		return _poisoned_expression(node.ptr) || _poisoned_expression(node.offset)
	case ^hir.Cast_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Unit_Conversion_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Unit_Reinterpret_Expr:
		return _poisoned_expression(node.expr)
	case ^hir.Index_Expr:
		if _poisoned_expression(node.collection) {return true}
		for arg in node.args {
			switch a in arg {
			case hir.Expression:
				if _poisoned_expression(a) {return true}
			case ^hir.Index_Slice:
				if _poisoned_expression(a.start) ||
				   _poisoned_expression(a.end) ||
				   _poisoned_expression(a.step) {return true}
			}
		}
	case ^hir.Static_Call_Expr:
		for arg in node.args {if _poisoned_expression(arg) {return true}}
	case ^hir.Dynamic_Call_Expr:
		if _poisoned_expression(node.callee) {return true}
		for arg in node.args {if _poisoned_expression(arg) {return true}}
	case ^hir.Var_Expr, ^hir.Const_Expr, ^hir.Static_Func_Expr, hir.Type:
	case:
	}
	return false
}

_poisoned_block :: proc(block: ^hir.Block) -> bool {
	if block == nil {return false}
	for stmt in block.body {
		if _poisoned_statement(stmt) {
			return true
		}
	}
	return false
}

_poisoned_statement :: proc(stmt: hir.Statement) -> bool {

	switch node in stmt {
	case ^hir.Poison:
		when ODIN_DEBUG {diagnostics.emit(
				.Leftover_Poison,
				node.span,
				"poison node remains in HIR",
			)}
		return true
	case ^hir.Block:
		if _poisoned_block(node) {return true}
	case ^hir.Local_Variable:
		if _poisoned_expression(node.expr) || _poisoned_annotations(node.annotations) {return true}
	case ^hir.Return_Statement:
		if _poisoned_expression(node.value) {return true}
	case ^hir.Expr_Statement:
		if _poisoned_expression(node.expr) {return true}
	case ^hir.Assign_Statement:
		if _poisoned_expression(node.dest) {return true}
		if _poisoned_expression(node.expr) {return true}
	case ^hir.Compound_Assign_Statement:
		if _poisoned_expression(node.dest) {return true}
		if _poisoned_expression(node.expr) {return true}
	case ^hir.If_Statement:
		if _poisoned_expression(node.condition) || _poisoned_block(node.body) {return true}
		switch alt in node.alt {
		case ^hir.Block:
			if _poisoned_block(alt) {return true}
		case ^hir.If_Statement:
			if _poisoned_if(alt) {return true}
		}
	case ^hir.Each_Loop:
		if node.index != nil && _poisoned_expression(node.index.expr) ||
		   node.value != nil && _poisoned_expression(node.value.expr) ||
		   _poisoned_block(node.body) {return true}
		switch over in node.over {
		case hir.Expression:
			if _poisoned_expression(over) {return true}
		case ^hir.Range_Expr:
			if _poisoned_expression(over.start) || _poisoned_expression(over.end) {return true}
		}
	case ^hir.Step_Loop:
		if _poisoned_expression(node.condition) || _poisoned_block(node.body) {return true}
		for init in node.init {if _poisoned_expression(init.expr) {return true}}
		for step in node.pre_steps {
			if _poisoned_statement(step) {return true}
		}
		for step in node.post_steps {
			if _poisoned_statement(step) {return true}
		}
	}

	return false
}

_poisoned_if :: proc(stmt: ^hir.If_Statement) -> bool {
	if stmt == nil {return false}
	if _poisoned_expression(stmt.condition) || _poisoned_block(stmt.body) {return true}
	switch alt in stmt.alt {
	case ^hir.Block:
		return _poisoned_block(alt)
	case ^hir.If_Statement:
		return _poisoned_if(alt)
	}
	return false
}

// _commit_hir_items freezes the declaration collections for validation. No
// declarations may be appended after this point because a later reallocation
// would leave Translation_Unit holding stale slices.
_commit_hir_items :: proc(ts: ^Translation_State) {
	assert(ts != nil)
	assert(ts.output != nil)

	rt_sym := make(map[common.Identifier]hir.Symbol, ts.output.allocator)

	for id, symbol in ts.symbol_resolver.runtime_pkg.defined_symbols {
		#partial switch sym in symbol {
		case ^resolver.Function:
			rt_sym[id] = sym.hir
		case ^resolver.Struct_Type:
			rt_sym[id] = sym.hir
		case ^resolver.Enum_Type:
			rt_sym[id] = sym.hir
		case ^resolver.Interface_Type:
			rt_sym[id] = sym.hir
		case ^resolver.Interface_Impl:
			rt_sym[id] = sym.hir
		case ^resolver.Global_Variable:
			rt_sym[id] = sym.hir
		case ^resolver.Annotation:
			rt_sym[id] = sym.hir
		}
		// other symbols do not make their way to the MIR and are not needed for lowering
	}

	ts.output.runtime_symbols = rt_sym
	ts.output.types = ts.hir_items.types[:]
	ts.output.funcs = ts.hir_items.funcs[:]
	ts.output.variables = ts.hir_items.variables[:]
	ts.output.units = ts.hir_items.units[:]
	ts.output.capabilities = ts.hir_items.capabilities[:]
	ts.output.annotations = ts.hir_items.annotations[:]

	ts.hir_items = {}
}
