package main

import "core:fmt"
import "core:os"

import c_backend "backends/c"
import "frontend/analysis"
import "frontend/diagnostics"
import "frontend/lowering"
import "frontend/mir"
import "frontend/resolver"

build :: proc(entry_point: string, backend_id: string = "c") {
	resolver_alive := true
	res: resolver.Resolver
	resolver.init(&res)
	defer if resolver_alive {
		resolver.destroy(&res)
	}

	entry_pkg, load_err := resolver.load_package(&res, entry_point, file_as_package = true)
	diagnostics.report_and_exit()
	if load_err != .OK {
		os.exit(1)
	}

	tu, sem_err := analysis.build_hir(&res, entry_pkg)
	diagnostics.report_and_exit()
	if sem_err != .OK {
		os.exit(1)
	}

	resolver.destroy(&res)
	resolver_alive = false

	mod := lowering.hir_to_mir(tu)
	/*
	stdout := os.to_writer(os.stdout)
	for func in mod.functions {
		fmt.println()
		fmt.printfln("; === fn%d (%s) ===", func.id, func.name)
		for block in func.blocks {
			mir.dump_block(stdout, block)
		}
	}
	*/

	backend, err := c_backend.create(entry_point, nil)
	assert(err == nil)
	defer c_backend.destroy(backend)
	err = c_backend.output(backend, &mod)
	assert(err == nil)
}
