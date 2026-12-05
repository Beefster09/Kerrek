package analysis

import "base:runtime"
import "core:mem"

import "../../common"
import "../ast"
import "../hir"
import "../resolver"
import "../units"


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

init_state :: proc(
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

// commit_hir_items freezes the declaration collections for validation. No
// declarations may be appended after this point because a later reallocation
// would leave Translation_Unit holding stale slices.
commit_hir_items :: proc(ts: ^Translation_State) {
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

destroy_state :: proc(ts: ^Translation_State) {
	if ts == nil {
		return
	}
	units.destroy_conversions(&ts.unit_conversions)
	mem.dynamic_arena_destroy(&ts.scratch_arena)
	ts^ = {}
}
