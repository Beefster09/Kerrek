package c_backend

import "core:fmt"
import "core:io"
import "core:slice"
import "core:strings"

import "../../common"
import "../../frontend/mir"

_write_functions :: proc(b: ^Backend, module: ^mir.Module) {
	for &func in module.functions {
		_write_func_signature(b, &func)
		io.write_string(b.w, ";\n")
	}
	io.write_string(b.w, "\n")
	for &func in module.functions {
		_define_func(b, module, &func)
	}
}

_define_func :: proc(b: ^Backend, module: ^mir.Module, func: ^mir.Function) {
	fmt.wprintfln(b.w, "// %s(...)", func.name, flush = false)
	_write_func_signature(b, func)
	io.write_string(b.w, " {\n")

	for var in func.locals {
		io.write_string(b.w, "\t")
		_declare(b.w, var.type, fmt.tprintf("l%d", var.id))
		io.write_string(b.w, ";\n")
	}

	for block in func.blocks {
		fmt.wprintf(b.w, "b%d:\n", block.id, flush = false)

		for op in block.ops {
			_translate_instruction(b, module, func, op)
		}

		_translate_terminator(b, block.end)
	}

	io.write_string(b.w, "}\n\n")
}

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

_translate_instruction :: proc(
	b: ^Backend,
	module: ^mir.Module,
	func: ^mir.Function,
	instruction: mir.Instruction,
) {
	io.write_string(b.w, "\t")
	switch op in instruction {
	case mir.Set:
		assert(op.dest != nil)
		if _is_trivially_assignable(module, func, op.dest) {
			_write_writable(b.w, op.dest)
			io.write_string(b.w, " = ")
			_write_operand(b.w, op.value)
		} else {
			io.write_string(b.w, "memcpy(&")
			_write_writable(b.w, op.dest)
			io.write_string(b.w, ", &")
			_write_operand(b.w, op.value)
			io.write_string(b.w, ", sizeof(")
			_write_writable(b.w, op.dest)
			io.write_string(b.w, "))")
		}
	case mir.Clear:
		assert(op.dest != nil)
		io.write_string(b.w, "memset(&")
		_write_writable(b.w, op.dest)
		io.write_string(b.w, ", 0, sizeof(")
		_write_writable(b.w, op.dest)
		io.write_string(b.w, "))")
	case mir.Convert:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = (")
		_declare(b.w, op.type, "")
		io.write_string(b.w, ")")
		_write_operand(b.w, op.value)
	case mir.Get_Addr:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = &(")
		_write_operand(b.w, op.of)
		io.write_string(b.w, ")")
	case mir.Add:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " + ")
		_write_operand(b.w, op.rhs)
	case mir.Sub:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " - ")
		_write_operand(b.w, op.rhs)
	case mir.Mul:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " * ")
		_write_operand(b.w, op.rhs)
	case mir.Div:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " / ")
		_write_operand(b.w, op.rhs)
	case mir.Rem:
		assert(op.dest != nil)
		// this might not work for floats...
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " % ")
		_write_operand(b.w, op.rhs)
	case mir.Negate:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = -")
		_write_operand(b.w, op.value)
	case mir.Logical_Not:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = !")
		_write_operand(b.w, op.value)
	case mir.Bitwise_Complement:
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ~")
		_write_operand(b.w, op.value)
	case mir.Bitwise_And:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " & ")
		_write_operand(b.w, op.rhs)
	case mir.Bitwise_Or:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " | ")
		_write_operand(b.w, op.rhs)
	case mir.Bitwise_Xor:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " ^ ")
		_write_operand(b.w, op.rhs)
	case mir.Shift_Left:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " << ")
		_write_operand(b.w, op.rhs)
	case mir.Shift_Right:
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		_write_operand(b.w, op.lhs)
		io.write_string(b.w, " >> ")
		_write_operand(b.w, op.rhs)
	case mir.Rotate_Left, mir.Rotate_Right:
		panic("C backend bit rotations are not implemented")
	case mir.Truncate:
		trunc := op
		assert(op.dest != nil)
		_write_writable(b.w, op.dest)
		io.write_string(b.w, " = ")
		#partial switch trunc.type {
		case .Real64:
			io.write_string(b.w, "trunc(")
		case .Real32:
			io.write_string(b.w, "truncf(")
		case .Real16:
			io.write_string(b.w, "trunc16(")
		case:
			unreachable()
		}
		_write_operand(b.w, op.value)
		io.write_string(b.w, ")")
	case mir.Call:
		if op.dest != nil {
			_write_writable(b.w, op.dest)
			io.write_string(b.w, " = ")
		}
		switch fn in op.func {
		case common.Symbol_ID:
			fmt.wprintf(b.w, "kfn%d(", fn, flush = false)
		case common.Identifier:
			fmt.wprintf(b.w, "%s(", fn, flush = false)
		}
		for arg, i in op.args {
			if i > 0 {
				io.write_string(b.w, ", ")
			}
			_write_operand(b.w, arg)
		}
		io.write_string(b.w, ")")
	case mir.Indirect_Call:
		if op.dest != nil {
			_write_writable(b.w, op.dest)
			io.write_string(b.w, " = ")
		}
		io.write_string(b.w, "(*")
		_write_operand(b.w, op.func)
		io.write_string(b.w, ")(")
		for arg, i in op.args {
			if i > 0 {
				io.write_string(b.w, ", ")
			}
			_write_operand(b.w, arg)
		}
		io.write_string(b.w, ")")
	case mir.Intrinsic:
		if op.dest != nil {
			_write_writable(b.w, op.dest)
			io.write_string(b.w, " = ")
		}
		io.write_string(b.w, "intrin_")
		io.write_string(b.w, string(op.id))
		io.write_string(b.w, "(")
		for arg, i in op.args {
			if i > 0 {
				io.write_string(b.w, ", ")
			}
			_write_operand(b.w, arg)
		}
		io.write_string(b.w, ")")
	case mir.Debug_Marker:
		fmt.wprintf(b.w, "// %s", op.span, flush = false)
		return
	}
	io.write_string(b.w, ";\n")
}

_translate_terminator :: proc(b: ^Backend, end: mir.Terminator) {
	io.write_string(b.w, "\t")
	switch term in end {
	case mir.Jump:
		fmt.wprintf(b.w, "goto b%d", term.next, flush = false)
	case mir.Branch_Zero:
		io.write_string(b.w, "if (")
		_write_operand(b.w, term.value)
		fmt.wprintf(
			b.w,
			") goto b%d;\n\t\telse goto b%d",
			term.nz_branch,
			term.z_branch,
			flush = false,
		)
	case mir.Branch_Less:
		io.write_string(b.w, "if (")
		_write_operand(b.w, term.lhs)
		io.write_string(b.w, " < ")
		_write_operand(b.w, term.rhs)
		fmt.wprintf(
			b.w,
			") goto b%d;\n\t\telse goto b%d",
			term.lt_branch,
			term.ge_branch,
			flush = false,
		)
	case mir.Branch_Equal:
		io.write_string(b.w, "if (")
		_write_operand(b.w, term.lhs)
		io.write_string(b.w, " == ")
		_write_operand(b.w, term.rhs)
		fmt.wprintf(
			b.w,
			") goto b%d;\n\t\telse goto b%d",
			term.eq_branch,
			term.ne_branch,
			flush = false,
		)
	case mir.Weak_Ptr_Valid:
	case mir.Switch:
	case mir.Return:
		io.write_string(b.w, "return")
		if term.value != nil {
			io.write_string(b.w, " ")
			_write_operand(b.w, term.value)
		}
	case mir.Fail:
		// TODO: catch isn't implemented yet, so this calls abort() for now
		io.write_string(b.w, "printf(\"fail statement encountered\"); abort()")
	}
	io.write_string(b.w, ";\n")
}

_is_trivially_assignable :: proc(
	module: ^mir.Module,
	func: ^mir.Function,
	writable: mir.Writable,
) -> bool {
	type_is_assignable :: proc(type: mir.Type) -> bool {
		switch t in type {
		case mir.Primitive_Type:
			return true
		case ^mir.Struct_Type:
			return true
		case ^mir.Union_Type:
			return true
		case ^mir.Array_Type:
			return false
		case ^mir.Pointer_Type:
			return true
		}
		return false
	}
	switch d in writable {
	case nil:
		panic("you need to check for nil destinations before calling _is_trivially_assignable")
	case mir.New_Temp:
		return type_is_assignable(d.type)
	case mir.Local_Var:
		return type_is_assignable(func.locals[d.id].type)
	case mir.Global_Var:
		for var in module.globals {
			if var.id == d.id {
				return type_is_assignable(var.type)
			}
		}
	case mir.Place:
		return true // TEMP: probably wrong
	}

	return false
}

_write_operand :: proc(w: io.Writer, value: mir.Operand) {
	switch v in value {
	case mir.Constant:
		_write_primitive_operand(w, v)
	case mir.Temp:
		_write_primitive_operand(w, v)
	case mir.Local_Var:
		_write_primitive_operand(w, v)
	case mir.Global_Var:
		_write_primitive_operand(w, v)
	case mir.Parameter:
		_write_primitive_operand(w, v)
	case mir.Place:
		_write_place(w, v)
	}
}

_write_primitive_operand :: proc(w: io.Writer, value: mir.Primitive_Operand) {
	switch v in value {
	case mir.Constant:
		switch x in v {
		case i128:
			lohi := transmute([2]u64)x
			fmt.wprintf(w, "(((KInt128)%dULL) << 64 | %dULL)", lohi[1], lohi[0], flush = false)
		case i64:
			fmt.wprintf(w, "((int64_t)%dLL)", x, flush = false)
		case i32:
			fmt.wprintf(w, "((int32_t)%dL)", x, flush = false)
		case i16:
			fmt.wprintf(w, "((int16_t)%d)", x, flush = false)
		case i8:
			fmt.wprintf(w, "((int8_t)%d)", x, flush = false)
		case u128:
			lohi := transmute([2]u64)x
			fmt.wprintf(w, "(((KUInt128)%dULL) << 64 | %dULL)", lohi[1], lohi[0], flush = false)
		case u64:
			fmt.wprintf(w, "((uint64_t)%dULL)", x, flush = false)
		case u32:
			fmt.wprintf(w, "((uint32_t)%dUL)", x, flush = false)
		case u16:
			fmt.wprintf(w, "((uint16_t)%d)", x, flush = false)
		case u8:
			fmt.wprintf(w, "((uint8_t)%d)", x, flush = false)
		case f64:
			bits := transmute(u64)x
			sign := "-" if bits & (1 << 63) != 0 else ""
			mantissa := bits & (1 << 52 - 1)
			exp := i64((bits & (0x7ff << 52)) >> 52)
			if exp > 0 { 	// normal
				fmt.wprintf(
					w,
					"((double)%s0x1.%013xp%d)",
					sign,
					mantissa,
					exp - 1023,
					flush = false,
				)
			} else { 	// subnormal
				fmt.wprintf(w, "((double)%s0x0.%013xp-1022)", sign, mantissa, flush = false)
			}
		case f32:
			bits := transmute(u32)x
			sign := "-" if bits & (1 << 31) != 0 else ""
			mantissa := bits & (1 << 23 - 1)
			exp := i32((bits & (0xff << 23)) >> 23)
			if exp > 0 { 	// normal
				fmt.wprintf(
					w,
					"((float)%s0x1.%06xp%d)",
					sign,
					mantissa << 1,
					exp - 127,
					flush = false,
				)
			} else { 	// subnormal
				fmt.wprintf(w, "((float)%s0x0.%06xp-126)", sign, mantissa << 1, flush = false)
			}
		case f16:
			bits := transmute(u16)x
			sign := "-" if bits & (1 << 15) != 0 else ""
			mantissa := bits & (1 << 10 - 1)
			exp := i16((bits & (0x1f << 10)) >> 10)
			if exp > 0 { 	// normal
				fmt.wprintf(
					w,
					"((KReal16)%s0x1.%03xp%d)",
					sign,
					mantissa << 2,
					exp - 15,
					flush = false,
				)
			} else { 	// subnormal
				fmt.wprintf(w, "((KReal16)%s0x0.%03xp-126)", sign, mantissa << 2, flush = false)
			}
		case bool:
			io.write_string(w, "true" if x else "false")
		case string:
			io.write_string(w, "KSTR(\"")
			for i in 0 ..< len(x) {
				c := x[i]
				switch c {
				case 0 ..< ' ', '\'', '"', 0x7f ..= 0xff:
					fmt.wprintf(w, "\\x%02x", c, flush = false)
				case:
					io.write_byte(w, c)
				}
			}
			io.write_string(w, "\")")
		case nil:
			io.write_string(w, "NULL")
		}
	case mir.Temp:
		fmt.wprintf(w, "t%d", v.id, flush = false)
	case mir.Local_Var:
		fmt.wprintf(w, "l%d", v.id, flush = false)
	case mir.Global_Var:
		fmt.wprintf(w, "krk_global%d", v.id, flush = false)
	case mir.Parameter:
		fmt.wprintf(w, "p%d", v.index, flush = false)
	}
}

_write_writable :: proc(w: io.Writer, dest: mir.Writable) {
	switch d in dest {
	case nil:
		panic("you need to check for nil destinations before calling _write_writable")
	case mir.New_Temp:
		_declare(w, d.type, fmt.tprintf("t%d", d.id))
	case mir.Local_Var:
		fmt.wprintf(w, "l%d", d.id, flush = false)
	case mir.Global_Var:
		fmt.wprintf(w, "krk_global%d", d.id, flush = false)
	case mir.Place:
		_write_place(w, d)
	}
}

_write_place :: proc(out: io.Writer, place: mir.Place) {
	sb: strings.Builder
	strings.builder_init(&sb, context.temp_allocator)
	w := strings.to_writer(&sb)

	switch v in place.base {
	case mir.Temp:
		_write_primitive_operand(w, v)
	case mir.Local_Var:
		_write_primitive_operand(w, v)
	case mir.Global_Var:
		_write_primitive_operand(w, v)
	case mir.Parameter:
		_write_primitive_operand(w, v)
	}

	skip_next := false
	for &step, i in place.projection {
		if skip_next {
			skip_next = false
			continue
		}

		next: mir.Projection_Step
		if i + 1 < len(place.projection) {
			next = place.projection[i + 1]
		}

		switch &step in step {
		case mir.Dereference:
			if next, next_is_field := next.(mir.Field_Of); next_is_field {
				strings.write_string(&sb, "->")
				strings.write_string(&sb, string(next.field))
				skip_next = true
			} else {
				base := strings.to_string(sb)
				strings.builder_init(&sb, context.temp_allocator)

				strings.write_string(&sb, "(*")
				strings.write_string(&sb, base)
				strings.write_string(&sb, ")")
			}

		case mir.Index_Of:
			strings.write_string(&sb, "[")
			_write_primitive_operand(w, step.index)
			strings.write_string(&sb, "]")

		case mir.Field_Of:
			strings.write_string(&sb, ".")
			strings.write_string(&sb, string(step.field))

		case mir.Pointer_Cast:
			base := strings.to_string(sb)
			strings.builder_init(&sb, context.temp_allocator)

			strings.write_string(&sb, "(")
			_declare(w, &step.type, "")
			strings.write_string(&sb, ")(")
			strings.write_string(&sb, base)
			strings.write_string(&sb, ")")

		case mir.Byte_Offset:
			base := strings.to_string(sb)
			strings.builder_init(&sb, context.temp_allocator)

			strings.write_string(&sb, "(")
			_declare(w, step.end_type, "") // ending cast
			strings.write_string(&sb, ")(((char*)") // char* cast to make offsets per-byte rather than per-element
			strings.write_string(&sb, base)
			strings.write_string(&sb, ") + ")
			_write_primitive_operand(w, step.offset)
			strings.write_string(&sb, ")")
		}
	}

	io.write_string(out, strings.to_string(sb))
}
