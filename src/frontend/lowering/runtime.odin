package lowering

import "core:fmt"
import "core:reflect"
import "core:slice"

import "../../common"
import "../hir"
import "../mir"

@(rodata)
RUNTIME_INTRINSICS := [?]struct {
	from, to: common.Identifier,
}{{"str_len", "raw_string_len"}}

get_runtime_type :: proc(t: ^Translation_Context, name: common.Identifier) -> mir.Type {
	#partial switch symbol in t.src.runtime_symbols[name] {
	case ^hir.Struct_Type:
		return lower_type(t, symbol)
	case ^hir.Interface:
		return lower_type(t, symbol)
	case ^hir.Enum_Type:
		return lower_type(t, symbol)
	case ^hir.Distinct_Type:
		return lower_type(t, symbol)
	}

	fmt.panicf(
		"expected core::runtime.%s to be a type, but was a %T",
		name,
		reflect.get_union_variant(t.src.runtime_symbols[name]),
	)
}

get_runtime_func :: proc(
	t: ^Translation_Context,
	name: common.Identifier,
) -> ^hir.Func_Definition {
	symbol, exists := t.src.runtime_symbols[name]
	if !exists {
		fmt.panicf("core::runtime.%s was not found", name)
	}

	if func, is_func := symbol.(^hir.Func_Definition); is_func {
		return func
	} else {
		fmt.panicf(
			"expected core::runtime.%s to be a function, but was a %T",
			name,
			reflect.get_union_variant(t.src.runtime_symbols[name]),
		)
	}

	unreachable()
}

lower_as_runtime_call :: proc(
	fb: ^Func_Builder,
	fn_name: common.Identifier,
	args: ..mir.Operand,
) -> mir.Operand {
	fn := get_runtime_func(fb.ctx, fn_name)
	dest, out := _new_tmp(fb, fn.ret.type)
	_append_ops(fb, mir.Call{dest = dest, func = fn.id, args = slice.clone(args)})
	return out
}
