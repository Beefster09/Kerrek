package c99

import "core:fmt"
import "core:io"
import "core:strings"

import "../../frontend/mir"

_write_functions :: proc(b: ^Backend, module: ^mir.Module) {
	for &func in module.functions {
		_write_func_signature(b, &func)
		io.write_string(b.w, ";\n")
	}
	for &func in module.functions {
		_define_func(b, &func)
	}
}
_define_func :: proc(b: ^Backend, func: ^mir.Function) {}

_write_func_signature :: proc(b: ^Backend, func: ^mir.Function) {
	sb: strings.Builder
	strings.builder_init(&sb, allocator = context.temp_allocator)
	w := strings.to_writer(&sb)

	if .No_Mangle in func.flags {
		fmt.sbprintf(&sb, "%s", func.name)
	} else {
		fmt.sbprintf(&sb, "kfn%d", func.id)
	}

	strings.write_rune(&sb, '(')
	if len(func.params) == 0 {
		strings.write_string(&sb, "void")
	} else {
		for param, i in func.params {
			if i > 0 {
				strings.write_string(&sb, ", ")
			}
			_declare(w, param.type, fmt.tprintf("p%d", param.index))
		}
	}
	strings.write_rune(&sb, ')')

	_declare(b.w, func.ret, strings.to_string(sb))
}
