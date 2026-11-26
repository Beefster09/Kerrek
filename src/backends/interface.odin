package backends

import "core:os"

import "../frontend/mir"

Interface :: struct {
	constructor: ConstructorProc,
	destructor:  DestructorProc,
	emit:        EmitProc,
}

ConstructorProc :: #type proc(entry_src: string, dest: Maybe(string)) -> (rawptr, Error)
DestructorProc :: #type proc(data: rawptr)
EmitProc :: #type proc(data: rawptr, module: ^mir.Module) -> Error

Error :: union {
	os.Error,
}
