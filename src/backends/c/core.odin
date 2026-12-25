package c_backend

import "base:runtime"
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
	destructor  = cast(iface.DestructorProc)destroy,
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
			alloc_err: runtime.Allocator_Error
			if os.is_dir(entry_src) {
				out_path, alloc_err = strings.concatenate(
					{strings.trim_right(entry_src, "/\\"), C_FILE_EXT},
					context.temp_allocator,
				)
			} else {
				out_path, alloc_err = filepath.join(
					{
						filepath.dir(entry_src),
						strings.concatenate(
							{filepath.short_stem(entry_src), C_FILE_EXT},
							context.temp_allocator,
						),
					},
					context.temp_allocator,
				)
			}

			if alloc_err != nil {
				return nil, alloc_err
			}
		}

		file, err := os.open(out_path, {.Create, .Write, .Trunc})
		if err != nil {
			return nil, err
		}

		b.file = file
		b.w = os.to_stream(file)
	}

	return b, nil
}

destroy :: proc(b: ^Backend) {
	if b.file != nil {
		os.close(b.file)
	}
}

@(rodata)
PRELUDE := #load("runtime/prelude.h")
@(rodata)
ENTRY := #load("runtime/entry.c")

output :: proc(b: ^Backend, module: ^mir.Module) -> iface.Error {
	io.write(b.w, PRELUDE)
	_write_types(b, module)
	_write_globals(b, module)
	_write_functions(b, module)
	fmt.wprintfln(b.w, "#define KERREK_PRE_ENTRY kfn%d", module.pre_entry.id, flush = false)
	fmt.wprintfln(b.w, "#define KERREK_ENTRYPOINT kfn%d", module.entry.id, flush = false)
	io.write(b.w, ENTRY)

	return nil
}

Backend :: struct {
	file: ^os.File,
	w:    io.Writer,
}
