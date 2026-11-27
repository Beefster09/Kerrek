package c99

import "core:fmt"
import "core:io"

import "../../frontend/mir"

_declare :: proc(w: io.Writer, type: mir.Type, thing: string) {
	switch t in type {
	case nil:
		io.write_string(w, "void ")
		io.write_string(w, thing)

	case mir.Primitive_Type:
		fmt.wprint(w, C_PRIMITIVES[t], thing)

	case ^mir.Struct_Type:
		fmt.wprintf(w, "struct %s %s", t.name, thing)
	case ^mir.Union_Type:
		fmt.wprintf(w, "union %s %s", t.name, thing)
	case ^mir.Array_Type:
		// array declarations are insane
		panic("not implemented[]")
	case ^mir.View_Type:
		fmt.wprintf(w, "KView%d %s", t.dimensions, thing)
	case ^mir.Map_Type:
		fmt.wprintf(w, "KMap %s", thing)
	case ^mir.Pointer_Type:
		// pointer declarations are a little unhinged
		panic("not *implemented")
	}
}
