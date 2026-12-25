package c_backend

import "core:fmt"
import "core:io"

import "../../frontend/mir"

@(rodata)
C_PRIMITIVES := [mir.Primitive_Type]string {
	.Int256  = "KInt256",
	.Int128  = "KInt128",
	.Int64   = "int64_t",
	.Int32   = "int32_t",
	.Int16   = "int16_t",
	.Int8    = "int8_t",
	.UInt128 = "KUInt128",
	.UInt64  = "uint64_t",
	.UInt32  = "uint32_t",
	.UInt16  = "uint16_t",
	.UInt8   = "uint8_t",
	.Real64  = "double",
	.Real32  = "float",
	.Real16  = "KReal16",
	.Boolean = "bool",
	.RawPtr  = "void*",
}

_write_types :: proc(b: ^Backend, module: ^mir.Module) {
	for type in module.type_defs {
		_forward_declare_type(b, type)
	}
	io.write_string(b.w, "\n")
	for type in module.type_defs {
		_define_type(b, type)
	}
}

_forward_declare_type :: proc(b: ^Backend, type: mir.Type_Def) {
	switch t in type {
	case ^mir.Struct_Type:
		fmt.wprintfln(b.w, "typedef struct s{0:d} krk_s{0:d};", t.id, flush = false)
	case ^mir.Union_Type:
		fmt.wprintfln(b.w, "typedef union s{0:d} krk_u{0:d};", t.id, flush = false)
	}
}

_define_type :: proc(b: ^Backend, type: mir.Type_Def) {
	switch t in type {
	case ^mir.Struct_Type:
		io.write_string(b.w, "struct s")
		io.write_uint(b.w, uint(t.id))
		io.write_string(b.w, " {\n")
		for field in t.fields {
			io.write_string(b.w, "\t")
			_declare(b.w, field.type, string(field.name))
			io.write_string(b.w, ";\n")
		}
		io.write_string(b.w, "};\n\n")
	case ^mir.Union_Type:
		io.write_string(b.w, "union u")
		io.write_uint(b.w, uint(t.id))
		io.write_string(b.w, " {\n")
		for variant in t.variants {
			io.write_string(b.w, "\t")
			_declare(b.w, variant.type, string(variant.name))
			io.write_string(b.w, ";\n")
		}
		io.write_string(b.w, "};\n\n")
	}
}
