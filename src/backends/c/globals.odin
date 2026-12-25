package c_backend

import "core:fmt"
import "core:io"
import "core:slice"

import "../../common"
import "../../frontend/mir"

_write_globals :: proc(b: ^Backend, module: ^mir.Module) {
	for var in module.globals {
		if .Foreign in var.flags {
			// HACK: don't declare stdio streams since the types don't match
			if !slice.contains([]common.Identifier{"stdin", "stdout", "stderr"}, var.name) {
				io.write_string(b.w, "extern ")
				_declare(b.w, var.type, string(var.name))
				io.write_string(b.w, ";\n")
			}
			fmt.wprintfln(b.w, "#define krk_global%d %s", var.id, var.name, flush = false)
		} else {
			_declare(b.w, var.type, fmt.tprintf("krk_global%d", var.id))
			io.write_string(b.w, ";\n")
		}
	}
}
