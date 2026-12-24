package lowering

import "base:runtime"
import "core:mem"

import "../../common"
import "../hir"
import "../mir"


hir_to_mir :: proc(h: ^hir.Module) -> mir.Module {
	ctx: Translation_Context
	_init_context(&ctx)
	ctx.src = h
	defer _cleanup_context(&ctx)
	// TODO: hand off the arena to the mir.Module, or store it there in the first place.

	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&arena)

	types := make([dynamic]mir.Type_Def, 0, len(h.types), ctx.allocator)
	vars := make([dynamic]mir.Global_Var_Def, 0, len(h.variables), ctx.allocator)
	funcs := make([dynamic]mir.Function, 0, len(h.funcs), ctx.allocator)

	for type in h.types {
		create_type_stub(&ctx, type)
	}

	for type in h.types {
		free_all(context.temp_allocator)
		def := lower_type_def(&ctx, type)
		if def != nil {
			append(&types, def)
		}
	}

	for var in h.variables {
		free_all(context.temp_allocator)
		type := lower_type(&ctx, var.type)
		append(
			&vars,
			{
				span = var.span,
				id = mir.Global_Var_ID(var.id),
				name = var.name.id,
				type = type,
				flags = var.flags,
			},
		)
		if .Foreign not_in var.flags {
			if const_value, is_const := var.expr.(^hir.Const_Expr); is_const {
				if _, is_zero := const_value.value.(hir.Zero_Of); !is_zero {
					panic("TODO: nonzero variable initialization")
				}
			}
		}
	}

	pre_entry: ^hir.Func_Definition
	{
		pe, pe_ok := h.runtime_symbols["_pre_entry"]
		assert(pe_ok, "missing _pre_entry func in core::runtime")
		pre_entry, pe_ok = pe.(^hir.Func_Definition)
		assert(pe_ok, "core::runtime._pre_entry is not a function")
	}

	pre_entry_index := -1
	entry_index := -1
	for func in h.funcs {
		free_all(context.temp_allocator)
		append(&funcs, lower_func(&ctx, func))
		if func == h.entry_point {
			entry_index = len(funcs) - 1
		} else if func == pre_entry {
			pre_entry_index = len(funcs) - 1
		}
	}

	shrink(&types)
	shrink(&vars)
	shrink(&funcs)
	return {
		type_defs = types[:],
		globals = vars[:],
		functions = funcs[:],
		entry = &funcs[entry_index],
		pre_entry = &funcs[pre_entry_index],
	}
}


Translation_Context :: struct {
	types_by_id: map[common.Symbol_ID]mir.Type_Def,
	src:         ^hir.Module,
	debug:       bool,
	arena:       mem.Dynamic_Arena,
	allocator:   runtime.Allocator,
}

_init_context :: proc(ctx: ^Translation_Context) {
	ctx.types_by_id = make(map[common.Symbol_ID]mir.Type_Def)
	mem.dynamic_arena_init(&ctx.arena)
	ctx.allocator = mem.dynamic_arena_allocator(&ctx.arena)
}
_cleanup_context :: proc(ctx: ^Translation_Context) {
	delete(ctx.types_by_id)
	// mem.dynamic_arena_destroy(&ctx.arena)
	// FIXME: the arena can't be freed here on the happy path; that can lead to use-after-free
	ctx^ = {}
}
