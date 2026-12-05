package resolver

import "core:fmt"


Builtin :: struct {
	id:        Symbol_ID,
	name:      Identifier,
	kind:      Builtin_Kind,
	namespace: Builtin_Namespace,
}

Builtin_Kind :: enum {
	Primitive_Type,
	Parametric_Type,
	Variable,
	Function,
	Annotation,
}

Builtin_Namespace :: enum {
	Prelude = 0,
	Unsafe,
	Floats,
	RTTI,
	SIMD,
	CLib,
}
NOT_A_BUILTIN :: Builtin_Namespace(-1)

FIRST_USER_SYMBOL_ID :: 10_000

BUILTIN_NAMESPACE_PACKAGES := [Builtin_Namespace]struct {
	path: string,
	name: Identifier,
} {
	.Prelude = {"builtins", "builtins"},
	.Unsafe  = {"unsafe", "unsafe"},
	.Floats  = {"floats", "floats"},
	.RTTI    = {"rtti", "rtti"},
	.SIMD    = {"simd", "simd"},
	.CLib    = {"bootstrap/clib", "clib"},
}

// Builtin symbol IDs are assigned from declaration order by initialize. This
// keeps them deterministic without requiring each builtin to maintain its own
// ID, and makes adding a builtin unable to collide with an existing ID.
BUILTINS := [?]Builtin {
	// Types.
	{name = "Int", kind = .Primitive_Type},
	{name = "Int128", kind = .Primitive_Type},
	{name = "Int64", kind = .Primitive_Type},
	{name = "Int32", kind = .Primitive_Type},
	{name = "Int16", kind = .Primitive_Type},
	{name = "Int8", kind = .Primitive_Type},
	{name = "UInt128", kind = .Primitive_Type},
	{name = "UInt64", kind = .Primitive_Type},
	{name = "UInt32", kind = .Primitive_Type},
	{name = "UInt16", kind = .Primitive_Type},
	{name = "UInt8", kind = .Primitive_Type},
	{name = "Decimal", kind = .Parametric_Type},
	{name = "Real64", kind = .Primitive_Type},
	{name = "Real32", kind = .Primitive_Type},
	{name = "Real16", kind = .Primitive_Type},
	{name = "Boolean", kind = .Primitive_Type},
	{name = "String", kind = .Primitive_Type},
	{name = "Rune", kind = .Primitive_Type},
	{name = "Byte", kind = .Primitive_Type},
	{name = "AnyDecimal", kind = .Primitive_Type}, // prob will go in RTTI eventually...
	{name = "TypeID", kind = .Primitive_Type, namespace = .RTTI},
	{name = "Any", kind = .Primitive_Type, namespace = .RTTI},
	{name = "RawPtr", kind = .Primitive_Type, namespace = .Unsafe},
	{name = "Pointer", kind = .Parametric_Type, namespace = .Unsafe},
	// Annotations.
	{name = "doc", kind = .Annotation},
	{name = "backing", kind = .Annotation},
	{name = "deprecated", kind = .Annotation},
	{name = "pure", kind = .Annotation},
	{name = "layout", kind = .Annotation},
	// Functions.
	{name = "len", kind = .Function},
	{name = "cap", kind = .Function},
	{name = "append", kind = .Function},
	{name = "owned_shallow_clone", kind = .Function},
	{name = "owned_deep_clone", kind = .Function},
	{name = "shared_shallow_clone", kind = .Function},
	{name = "shared_deep_clone", kind = .Function},

	// CLib
	{namespace = .CLib, name = "FILE", kind = .Primitive_Type},
	{namespace = .CLib, name = "stdout", kind = .Variable},
	{namespace = .CLib, name = "stderr", kind = .Variable},
	{namespace = .CLib, name = "stdin", kind = .Variable},
	{namespace = .CLib, name = "fwrite", kind = .Function},
}

_builtins: [Builtin_Namespace]map[Identifier]^Builtin

initialize :: proc() {
	for &b in _builtins {
		b = make(map[Identifier]^Builtin)
	}

	for &builtin, index in BUILTINS {
		builtin.id = Symbol_ID(index + 1)
		fmt.assertf(
			builtin.id != 0 && builtin.id < FIRST_USER_SYMBOL_ID,
			"builtin %q has symbol ID %d outside the builtin range",
			builtin.name,
			builtin.id,
		)

		fmt.assertf(
			builtin.name not_in _builtins[builtin.namespace],
			"duplicate %s builtin name %q",
			builtin.namespace,
			builtin.name,
		)
		_builtins[builtin.namespace][builtin.name] = &builtin
	}
}

builtin_lookup :: proc(name: Identifier) -> Symbol {
	if builtin, ok := _builtins[.Prelude][name]; ok {
		return builtin
	}
	return nil
}
