package lowering

import "core:fmt"
import "core:reflect"

import "../../common"
import "../hir"
import "../mir"

Any_Struct := mir.Struct_Type {
	name   = "KAny",
	fields = {{name = "data", type = .RawPtr}, {name = "type", type = .UInt64}},
}

Any_Decimal_Struct := mir.Struct_Type {
	name   = "KAnyDecimal",
	fields = {
		{name = "significand", type = .Int256},
		{name = "digits", type = .UInt8},
		{name = "scale", type = .Int8},
	},
}

Type_Erased_Dynamic_Array := mir.Struct_Type {
	name   = "KDynArray",
	fields = {
		{name = "data", type = .RawPtr},
		{name = "length", type = .Int64},
		{name = "capacity", type = .Int64},
	},
}

Type_Erased_View := mir.Struct_Type {
	name   = "KView1",
	fields = {
		{name = "data", type = .RawPtr},
		{name = "lengths", type = .Int64},
		{name = "strides", type = .Int64},
	},
}

create_type_stub :: proc(ctx: ^Translation_Context, type: hir.Type_Definition) {
	switch type in type {
	case ^hir.Struct_Type:
		out := new(mir.Struct_Type, ctx.allocator)
		out^ = {
			id   = type.id,
			name = type.name.id,
		}
		ctx.types_by_id[type.id] = out
	case ^hir.Enum_Type:
	case ^hir.Interface:
	case ^hir.Distinct_Type:
	}
}

lower_type_def :: proc(ctx: ^Translation_Context, type: hir.Type_Definition) -> mir.Type_Def {
	switch type in type {
	case ^hir.Struct_Type:
		fields := make([]mir.Field, len(type.fields), ctx.allocator)
		for field, i in type.fields {
			fields[i].name = field.name.id
			fields[i].type = lower_type(ctx, field.type)
		}

		out := ctx.types_by_id[type.id].(^mir.Struct_Type)
		out^ = {
			fields = fields,
		}
		return out
	case ^hir.Enum_Type:
	case ^hir.Interface:
	case ^hir.Distinct_Type:
	}

	return nil
}

lower_type :: proc(ctx: ^Translation_Context, type: hir.Type) -> mir.Type {
	switch type in type {
	case hir.Primitive_Type:
		switch type {
		case .Int:
			return mir.Primitive_Type.Int64
		case .Int128:
			return mir.Primitive_Type.Int128
		case .Int64:
			return mir.Primitive_Type.Int64
		case .Int32:
			return mir.Primitive_Type.Int32
		case .Int16:
			return mir.Primitive_Type.Int16
		case .Int8:
			return mir.Primitive_Type.Int8
		case .UInt128:
			return mir.Primitive_Type.UInt128
		case .UInt64:
			return mir.Primitive_Type.UInt64
		case .UInt32:
			return mir.Primitive_Type.UInt32
		case .UInt16:
			return mir.Primitive_Type.UInt16
		case .UInt8:
			return mir.Primitive_Type.UInt8
		case .Real64:
			return mir.Primitive_Type.Real64
		case .Real32:
			return mir.Primitive_Type.Real32
		case .Real16:
			return mir.Primitive_Type.Real16
		case .Boolean:
			return mir.Primitive_Type.Boolean
		case .String:
			return mir.Primitive_Type.String
		case .Rune:
			return mir.Primitive_Type.UInt32
		case .Byte:
			return mir.Primitive_Type.UInt8
		case .AnyDecimal:
			return &Any_Decimal_Struct
		case .TypeID:
			return mir.Primitive_Type.UInt64
		case .Any:
			return &Any_Struct
		}

	case hir.Fixed_Decimal:
		switch {
		case type.magnitude < common.INT64_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int64
		case type.magnitude < common.INT128_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int128
		case type.magnitude < common.INT256_DECIMAL_MAX_MAGNITUDE:
			return mir.Primitive_Type.Int256
		}

	case ^hir.Struct_Type:
		return ctx.types_by_id[type.id].(^mir.Struct_Type)

	case ^hir.Enum_Type:
	case ^hir.Distinct_Type:
		return lower_type(ctx, type.underlying)
	case ^hir.Interface:
	case ^hir.Generic_Type:
	case ^hir.Fixed_Array_Type:
		// TODO: figure out how to de-duplicate (or if it's even worth it)
		full_size := 1
		for dim in type.shape {
			full_size *= dim
		}
		arr := new(mir.Array_Type, ctx.allocator)
		arr^ = {
			elem = lower_type(ctx, type.elem),
			size = full_size,
		}
		return arr
	case ^hir.Dynamic_Array_Type:
		return &Type_Erased_Dynamic_Array
	case ^hir.View_Type:
		return &Type_Erased_View
	case ^hir.Map_Type:
	case ^hir.Optional_Type:
	case ^hir.Pointer_Type:
	case ^hir.Tagged_Type:
	case ^hir.Func_Type:
	}

	fmt.panicf("MIR type lowering not yet implemented for %T", reflect.get_union_variant(type))
}
