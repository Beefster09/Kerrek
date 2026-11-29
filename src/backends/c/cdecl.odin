package c_backend

import "core:fmt"
import "core:io"

import "../../frontend/mir"

_declare :: proc(w: io.Writer, type: mir.Type, thing: string) {
	_declare_base(w, type)
	if thing == "" && !_is_complex_ctype(type) {
		return
	}
	io.write_string(w, " ")
	_declare_left(w, type)
	io.write_string(w, thing)
	_declare_right(w, type)
}

_declare_base :: proc(w: io.Writer, type: mir.Type) {
	switch t in type {
	case nil:
		io.write_string(w, "void")

	case mir.Primitive_Type:
		io.write_string(w, C_PRIMITIVES[t])

	case ^mir.Struct_Type:
		fmt.wprintf(w, "struct %s", t.name)
	case ^mir.Union_Type:
		fmt.wprintf(w, "union %s", t.name)
	case ^mir.Array_Type:
		_declare_base(w, t.elem)
	case ^mir.View_Type:
		fmt.wprintf(w, "KView%d", t.dimensions)
	case ^mir.Map_Type:
		io.write_string(w, "KMap")
	case ^mir.Pointer_Type:
		_declare_base(w, t.to)
	}
}

_declare_left :: proc(w: io.Writer, type: mir.Type) {
	#partial switch t in type {
	case ^mir.Array_Type:
		_declare_left(w, t.elem)

	case ^mir.Pointer_Type:
		_declare_left(w, t.to)

		if _is_postfix_ctype(t.to) {
			io.write_string(w, "(")
		}

		io.write_string(w, "*")
	}
}

_declare_right :: proc(w: io.Writer, type: mir.Type) {
	#partial switch t in type {
	case ^mir.Array_Type:
		fmt.wprintf(w, "[%d]", t.size)
		_declare_right(w, t.elem)
	case ^mir.Pointer_Type:
		if _is_postfix_ctype(t.to) {
			io.write_string(w, ")")
		}
		_declare_right(w, t.to)
	}
}


_is_postfix_ctype :: proc(type: mir.Type) -> bool {
	#partial switch _ in type {
	case ^mir.Array_Type:
		return true
	case:
		return false
	}
}

_is_complex_ctype :: proc(type: mir.Type) -> bool {
	#partial switch _ in type {
	case ^mir.Array_Type, ^mir.Pointer_Type:
		return true
	case:
		return false
	}
}
