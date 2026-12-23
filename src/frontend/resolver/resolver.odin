package resolver

import "base:builtin"
import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

import "../../common"
import "../ast"
import "../diagnostics"
import "../parser"
import "../units"


KERREK_FILE_EXTENSION :: ".krk"
FIRST_USER_SYMBOL_ID :: 1

Resolver :: struct {
	project_root:     string,
	collections:      map[Identifier]string,
	next_symbol_id:   common.Symbol_ID,
	packages_by_path: map[string]^Package,
	packages:         [dynamic]^Package,
	runtime_pkg:      ^Package,
	files:            map[string]^File,
	units_by_id:      map[Symbol_ID]^Base_Unit,
	arena:            mem.Dynamic_Arena,
	allocator:        runtime.Allocator,
}

Load_Error :: enum {
	OK,
	Not_Found,
	Not_A_Directory,
	Not_A_File,
	Cannot_Read,
	Syntax_Error,
	Cannot_Resolve_Path,
	Other_OS_Error,
}

init :: proc(res: ^Resolver, project_root := "") {
	mem.dynamic_arena_init(&res.arena)
	res.allocator = mem.dynamic_arena_allocator(&res.arena)
	res.packages_by_path = make(map[string]^Package, res.allocator)
	res.packages = make([dynamic]^Package, res.allocator)
	res.files = make(map[string]^File, res.allocator)
	res.units_by_id = make(map[Symbol_ID]^Base_Unit, res.allocator)
	res.next_symbol_id = FIRST_USER_SYMBOL_ID

	if project_root != "" {
		cleaned, err := filepath.clean(project_root, res.allocator)
		res.project_root = cleaned if err == nil else project_root
	} else {
		root, err := os.get_working_directory(res.allocator)
		res.project_root = root if err == nil else "."
	}

	res.collections = make(map[Identifier]string, res.allocator)
	exe_dir, _ := os.get_executable_directory(context.temp_allocator)
	res.collections["core"], _ = filepath.join({exe_dir, "core"}, res.allocator)

	runtime_path, _ := filepath.join({exe_dir, "core/runtime"}, context.temp_allocator)
	runtime_pkg, load_rt_err := load_package(res, runtime_path)
	if load_rt_err != nil {
		fmt.eprintfln("cannot load runtime: %s", load_rt_err)
		diagnostics.report_and_exit()
	}
	res.runtime_pkg = runtime_pkg

	// defining std after core/runtime loads prevents it from depending on anything else

	res.collections["std"], _ = filepath.join({exe_dir, "std"}, res.allocator)
}

destroy :: proc(res: ^Resolver) {
	mem.dynamic_arena_destroy(&res.arena)
	res^ = {}
}

load_package :: proc(
	res: ^Resolver,
	path: string,
	file_as_package := false,
) -> (
	^Package,
	Load_Error,
) {
	abs_path, path_err := filepath.abs(path, context.temp_allocator)
	if path_err != nil {
		return nil, .Cannot_Resolve_Path
	}

	if cached, ok := res.packages_by_path[abs_path]; ok {
		return cached, .OK
	}

	pkg := new(Package, res.allocator)
	pkg.defined_symbols = make(map[Identifier]Symbol, res.allocator)
	res.packages_by_path[strings.clone(abs_path, res.allocator)] = pkg
	append(&res.packages, pkg)

	if file_as_package {
		pkg.name = Identifier(
			strings.intern_get(&common.ident_intern, filepath.stem(abs_path)) or_else panic(
				"unable to intern package name",
			),
		)
		file, err := _load_file(res, pkg, path)
		if err != nil {
			return nil, err
		}

		pkg.files = make([]^File, 1, res.allocator)
		pkg.files[0] = file

	} else {
		fd, open_err := os.open(abs_path)
		if open_err != nil {
			switch open_err {
			case os.General_Error.Not_Exist:
				return nil, .Not_Found
			case:
				return nil, .Other_OS_Error
			}
		}
		defer os.close(fd)

		dir_iter := os.read_directory_iterator_create(fd)
		defer os.read_directory_iterator_destroy(&dir_iter)

		pkg_files := make([dynamic]^File, res.allocator)
		load_errs := make([dynamic]Load_Error, context.temp_allocator)

		for entry, _ in os.read_directory_iterator(&dir_iter) {
			if filepath.ext(entry.name) == KERREK_FILE_EXTENSION {
				file, err := _load_file(res, pkg, entry.fullpath)
				if err == nil {
					append(&pkg_files, file)
				} else {
					append(&load_errs, err)
				}
			}
		}

		if len(load_errs) > 0 {
			// TODO: multi-error for loading
			return nil, load_errs[0]
		}

		pkg.files = pkg_files[:]
	}

	return pkg, .OK
}

_load_file :: proc(res: ^Resolver, pkg: ^Package, path: string) -> (^File, Load_Error) {
	cleaned_path, clean_err := filepath.clean(path, context.temp_allocator)
	if clean_err != nil {
		return nil, .Other_OS_Error
	}
	abs_path, abs_err := filepath.abs(cleaned_path, context.temp_allocator)
	if abs_err != nil {
		return nil, .Other_OS_Error
	}

	if cached, ok := res.files[abs_path]; ok {
		return cached, .OK
	}

	file_ast, parse_err := parser.parse(abs_path)
	if parse_err != .OK {
		fmt.eprintln(parse_err)
		return nil, .Syntax_Error
	}

	file := new(File, res.allocator)
	file^ = {
		src             = file_ast.source,
		src_ast         = file_ast,
		imports         = make(map[common.Identifier]^Import, res.allocator),
		defined_symbols = make([dynamic]Symbol, res.allocator),
		own_package     = pkg,
	}
	res.files[file_ast.source.file] = file

	for imp in file_ast.imports {
		import_path, core_ns, ok := _import_target(res, file, imp)
		if !ok {
			continue
		}

		if previous, exists := file.imports[imp.namespace.id]; exists {
			diagnostics.emit(
				.Import_Conflict,
				imp.span,
				"import of '%s' conflicts with existing import of '%s'",
				imp.namespace.id,
				previous.namespace.id,
			)
		}

		imported, import_err := load_package(res, import_path)
		if import_err != .OK {
			if core_ns == NOT_A_BUILTIN {
				diagnostics.emit(
					.Import_Not_Found,
					imp.span,
					"cannot load package at '%s' (%s)",
					import_path,
					import_err,
				)
				continue
			} else {
				imported = new(Package, res.allocator)
				imported^ = {
					name            = BUILTIN_NAMESPACE_PACKAGES[core_ns].name,
					defined_symbols = make(map[Identifier]Symbol),
				}
			}
		}

		if core_ns != NOT_A_BUILTIN {
			for name, builtin in _builtins[core_ns] {
				imported.defined_symbols[name] = builtin
			}
		}

		for used_name in imp.using_names {
			if used_name.id not_in imported.defined_symbols {
				diagnostics.emit(
					.Unresolved_Name,
					used_name.span,
					"package '%s' does not define '%s'",
					imp.namespace.id,
					used_name.id,
				)
			}
		}

		imp_symbol := new(Import, res.allocator)
		imp_symbol^ = {
			namespace = imp.namespace,
			pkg       = imported,
			use_names = imp.using_names,
		}
		file.imports[imp.namespace.id] = imp_symbol
	}

	for decl in file_ast.declarations {
		_add_global_symbol(res, file, decl)
	}

	return file, .OK
}

_import_target :: proc(
	res: ^Resolver,
	from: ^File,
	imp: ^ast.Import,
) -> (
	dir_path: string,
	special: Builtin_Namespace,
	all_ok: bool,
) {
	special = NOT_A_BUILTIN

	path_elems := make([dynamic]string, 0, len(imp.path), context.temp_allocator)
	is_core := false
	switch imp_root in imp.root {
	case ast.Name:
		is_core = imp_root.id == "core"
		if collection_root, ok := res.collections[imp_root.id]; ok {
			append(&path_elems, collection_root)
		} else {
			diagnostics.emit(
				.Invalid_Library_Collection,
				imp_root.span,
				"unknown library collection: '%s'",
				imp_root.id,
			)
		}
	case ast.Ancestor:
		dir := filepath.dir(from.src.file)
		for _ in 0 ..< imp_root {
			dir = filepath.dir(dir)
		}
		append(&path_elems, dir)
	case ast.Project_Root:
		append(&path_elems, res.project_root)
	case:
		return "", NOT_A_BUILTIN, false
	}

	for elem in imp.path {
		switch dir in elem.pkg {
		case string:
			append(&path_elems, dir)
		case common.Identifier:
			append(&path_elems, string(dir))
		}
	}

	path, err := filepath.join(path_elems[:], context.temp_allocator)
	assert(err == nil)

	if is_core {
		pkg_path, err := filepath.join(path_elems[1:], context.temp_allocator)
		assert(err == nil)

		for pkg, namespace in BUILTIN_NAMESPACE_PACKAGES {
			if pkg_path == pkg.path {
				special = namespace
				break
			}
		}
	}

	return path, special, true
}

file_lookup :: proc(file: ^File, name: Identifier) -> Symbol {
	if imp, ok := file.imports[name]; ok {
		return imp
	}
	if defined, ok := file.own_package.defined_symbols[name]; ok {
		return defined
	}
	for _, imp in file.imports {
		for using_name in imp.use_names {
			if name == using_name.id {
				if symbol, ok := imp.pkg.defined_symbols[name]; ok {
					return symbol
				}
			}
		}
	}
	return nil
}

new_symbol :: proc(
	res: ^Resolver,
	$T: typeid,
	name: Identifier,
) -> ^T where (intrinsics.type_field_type(T, "header") == _Symbol_Header) {
	symbol := new(T, res.allocator)
	symbol.id = intrinsics.atomic_add(&res.next_symbol_id, 1) // atomic add necessary for race conditions
	symbol.name = name
	return symbol
}

_add_global_symbol :: proc(res: ^Resolver, file: ^File, decl: ast.Top_Level_Declaration) {
	_real_add_symbol :: #force_inline proc(
		res: ^Resolver,
		file: ^File,
		node: $N,
		$S: typeid,
	) -> ^S {
		when type_of(node.name) == ast.Name {
			node_name := node.name
		} else {
			node_name: ast.Name
			if n, ok := node.name.?; ok {
				node_name = n
			} else {
				diagnostics.emit(
					.Unresolved_Name,
					node.span,
					"this %s is missing its name",
					type_info_of(S),
				)
				return nil
			}
		}
		shadow := _check_shadowing(file, node_name)
		if shadow == .Shadows_Global || shadow == .Shadows_Import {
			return nil
		}
		symbol := new_symbol(res, S, node_name.id)
		symbol.ast = node
		symbol.defined_in = file
		file.own_package.defined_symbols[node_name.id] = symbol
		append(&file.defined_symbols, symbol)
		return symbol
	}

	switch node in decl {
	case ^ast.Func_Definition:
		_real_add_symbol(res, file, node, Function)

	case ^ast.Type_Alias:
		if node.is_distinct {
			_real_add_symbol(res, file, node, Distinct_Type)
		} else {
			_real_add_symbol(res, file, node, Type_Alias)
		}

	case ^ast.Struct_Def:
		_real_add_symbol(res, file, node, Struct_Type)

	case ^ast.Enum_Def:
		_real_add_symbol(res, file, node, Enum_Type)

	case ^ast.Interface:
		_real_add_symbol(res, file, node, Interface_Type)

	case ^ast.Interface_Impl:
		_real_add_symbol(res, file, node, Interface_Impl)

	case ^ast.Constant_Def:
		_real_add_symbol(res, file, node, Constant)

	case ^ast.Global_Variable:
		_real_add_symbol(res, file, node, Global_Variable)

	case ^ast.Unit_Decl:
		symbol := _real_add_symbol(res, file, node, Base_Unit)
		if symbol != nil {
			res.units_by_id[symbol.id] = symbol
		}

	case ^ast.Unit_Alias_Decl:
		_real_add_symbol(res, file, node, Unit_Alias)

	case ^ast.Capability_Decl:
		_real_add_symbol(res, file, node, Capability)

	case ^ast.Annotation_Def:
		_real_add_symbol(res, file, node, Annotation)

	case ^ast.Foreign_Block:
		for fn in node.functions {
			symbol := _real_add_symbol(res, file, fn, Foreign_Function)
			if symbol != nil {
				symbol.block_annotations = node.annotations
				symbol.abi_id = node.abi_id
			}
		}
	}
}

_check_shadowing :: proc(file: ^File, name: ast.Name) -> enum {
		No_Shadowing,
		Shadows_Import,
		Shadows_Global,
		Shadows_Builtin,
	} {

	if existing := file_lookup(file, name.id); existing != nil {
		#partial switch ex in existing {
		case ^Import:
			diag := diagnostics.emit(
				.Import_Conflict,
				name.span,
				"'%s' conflicts with an imported name in this file",
				name.id,
			)
			diagnostics.reference(diag, ex.namespace.span, "'%s' was imported here")
			return .Shadows_Import
		case:
			diag := diagnostics.emit(
				.Duplicate_Global,
				name.span,
				"'%s' conflicts with a previously defined name in the package",
				name.id,
			)
			if previous_span, ok := span_of_name(existing); ok {
				diagnostics.reference(
					diag,
					previous_span,
					"'%s' was previously defined here",
					name.id,
				)
			}
			return .Shadows_Global
		}
	}

	if builtin_lookup(name.id) != nil {
		diagnostics.emit(.Builtin_Shadowing, name.span, "'%s' shadows a builtin name", name.id)
		return .Shadows_Builtin
	}

	return .No_Shadowing
}

_static_resolve_field :: proc(base: Symbol, field: ast.Name) -> Symbol {
	#partial switch symbol in base {
	case ^Import:
		if sym, ok := symbol.pkg.defined_symbols[field.id]; ok {
			return sym
		}
	case ^Base_Unit:
		_emit_namespace_error(field, symbol.name, "base unit")
	case ^Function:
		_emit_namespace_error(field, symbol.name, "function")
	case ^Capability:
		_emit_namespace_error(field, symbol.name, "capability")
	}
	return nil
}

_emit_namespace_error :: proc(field: ast.Name, base_name: Identifier, kind: string) {
	diagnostics.emit(
		.Invalid_Namespace_Access,
		field.span,
		"cannot get field '%s' of '%s' because it is a %s, which never has a namespace",
		field.id,
		base_name,
		kind,
	)
}


symbol_name :: proc(named: Symbol) -> Identifier {
	switch symbol in named {
	case ^Import:
		return symbol.namespace.id
	case ^Builtin:
		return symbol.name
	case ^Function:
		return symbol.name
	case ^Foreign_Function:
		return symbol.name
	case ^Type_Alias:
		return symbol.name
	case ^Constant:
		return symbol.name
	case ^Global_Variable:
		return symbol.name
	case ^Local_Variable:
		return symbol.name
	case ^Base_Unit:
		return symbol.name
	case ^Unit_Alias:
		return symbol.name
	case ^Capability:
		return symbol.name
	case ^Annotation:
		return symbol.name
	case ^Formal_Parameter:
		return symbol.name
	case ^Distinct_Type:
		return symbol.name
	case ^Struct_Type:
		return symbol.name
	case ^Enum_Type:
		return symbol.name
	case ^Interface_Type:
		return symbol.name
	case ^Interface_Impl:
		return symbol.name
	}
	return ""
}

span_of_name :: proc {
	symbol_span,
	expression_span,
}

symbol_span :: proc(named: Symbol) -> (common.Span, bool) {
	_get_name_span :: #force_inline proc(sym: $T) -> (common.Span, bool) {
		if sym.ast != nil {
			return sym.ast.name.span, true
		}
		when intrinsics.type_has_field(T, "hir") {
			if sym.hir != nil {
				return sym.hir.name.span, true
			}
		}
		return {}, false
	}
	switch symbol in named {
	case ^Import:
		return symbol.namespace.span, true
	case ^Builtin:
		return {}, false
	case ^Function:
		return _get_name_span(symbol)
	case ^Foreign_Function:
		if name, ok := symbol.ast.name.?; ok {
			return name.span, true
		}
	case ^Type_Alias:
		if symbol.ast != nil {
			return symbol.ast.name.span, true
		}
		return {}, false
	case ^Constant:
		return _get_name_span(symbol)
	case ^Global_Variable:
		return _get_name_span(symbol)
	case ^Local_Variable:
		return _get_name_span(symbol)
	case ^Base_Unit:
		return _get_name_span(symbol)
	case ^Unit_Alias:
		return _get_name_span(symbol)
	case ^Capability:
		return _get_name_span(symbol)
	case ^Annotation:
		return _get_name_span(symbol)
	case ^Formal_Parameter:
		return _get_name_span(symbol)
	case ^Distinct_Type:
		return {}, false // TODO
	// return _get_name_span(symbol)
	case ^Struct_Type:
		if name, ok := symbol.ast.name.?; ok {
			return name.span, true
		}
		return {}, false
	case ^Enum_Type:
		if name, ok := symbol.ast.name.?; ok {
			return name.span, true
		}
		return {}, false
	case ^Interface_Type:
		return _get_name_span(symbol)
	case ^Interface_Impl:
		return _get_name_span(symbol)
	}
	return {}, false
}

expression_span :: proc(expr: ast.Expression) -> common.Span {
	switch node in expr {
	case ^ast.Name_Expr:
		return node.span
	case ^ast.Field_Access_Expr:
		return node.span
	case ^ast.Placeholder_Expr:
		return node.span
	case ^ast.Scalar_Literal_Expr:
		return node.span
	case ^ast.Simple_Literal_Expr:
		return node.span
	case ^ast.Typed_Zero_Expr:
		return node.span
	case ^ast.Implicit_Enum_Expr:
		return node.span
	case ^ast.Move_Expr:
		return node.span
	case ^ast.Binop_Expr:
		return node.span
	case ^ast.Unary_Expr:
		return node.span
	case ^ast.Address_Of_Expr:
		return node.span
	case ^ast.Dereference_Expr:
		return node.span
	case ^ast.Cast_Expr:
		return node.span
	case ^ast.Unit_Conversion_Expr:
		return node.span
	case ^ast.Unit_Reinterpret_Expr:
		return node.span
	case ^ast.Index_Expr:
		return node.span
	case ^ast.Callish_Expr:
		return node.span
	case ^ast.Type_Expr_Expr:
		return node.span
	case ^ast.Unit_Expr:
		return node.span
	case:
		return {}
	}
}
