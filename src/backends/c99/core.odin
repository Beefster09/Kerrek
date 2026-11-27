package c99

import "core:fmt"
import "core:io"
import "core:os"
import "core:path/filepath"
import "core:strings"

import iface ".."
import "../../frontend/mir"

C_FILE_EXT :: ".c"

vtable :: iface.Interface {
	constructor = cast(iface.ConstructorProc)create,
	emit        = cast(iface.EmitProc)output,
}

create :: proc(
	entry_src: string,
	dest: Maybe(string),
) -> (
	ret_be: ^Backend,
	ret_err: iface.Error,
) {
	b := new(Backend)
	defer if ret_err != nil {
		free(b)
	}

	if dest == "-" {
		b.w = os.to_writer(os.stdout)
	} else {
		out_path: string
		if dest != nil {
			out_path = dest.?
		} else {
			if os.is_dir(entry_src) {
				out_path = strings.concatenate(
					{strings.trim_right(entry_src, "/\\"), C_FILE_EXT},
					context.temp_allocator,
				)
			} else {
				out_path = strings.concatenate(
					{filepath.short_stem(entry_src), C_FILE_EXT},
					context.temp_allocator,
				)
			}
		}

		file, err := os.open(out_path, {.Write, .Trunc})
		if err != nil {
			return nil, err
		}

		b.w = os.to_stream(file)
	}

	return b, nil
}

PRELUDE :: #load("prelude.h")

output :: proc(b: ^Backend, module: ^mir.Module) -> iface.Error {
	io.write(b.w, PRELUDE)
	_write_types(b, module)
	_write_globals(b, module)
	_write_functions(b, module)

	return nil
}

Backend :: struct {
	w: io.Writer,
}
