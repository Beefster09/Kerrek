package c99

import "core:fmt"
import "core:io"

import "../../frontend/mir"

@(rodata)
C_PRIMITIVES := [mir.Primitive_Type]string {
	.Int256  = "nonstd_int256",
	.Int128  = "nonstd_int128",
	.Int64   = "int64_t",
	.Int32   = "int32_t",
	.Int16   = "int16_t",
	.Int8    = "int8_t",
	.UInt128 = "nonstd_uint128",
	.UInt64  = "uint64_t",
	.UInt32  = "uint32_t",
	.UInt16  = "uint16_t",
	.UInt8   = "uint8_t",
	.Real64  = "double",
	.Real32  = "float",
	.Real16  = "nonstd_real16",
	.Boolean = "bool",
	.String  = "KString",
}

_write_types :: proc(b: ^Backend, module: ^mir.Module) {}
_forward_declare_types :: proc(b: ^Backend, module: ^mir.Module) {}
_define_types :: proc(b: ^Backend, module: ^mir.Module) {}
