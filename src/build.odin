package main

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:prof/spall"
import "core:text/table"
import "core:time"

import c_backend "backends/c"
import "frontend/analysis"
import "frontend/diagnostics"
import "frontend/lowering"
import "frontend/mir"
import "frontend/resolver"


ENABLE_PROFILE :: #config(PROFILE, ODIN_DEBUG)
when ENABLE_PROFILE {
	spall_ctx: spall.Context
	@(thread_local)
	spall_buffer: spall.Buffer

	@(instrumentation_enter)
	spall_enter :: proc "contextless" (
		proc_address, call_site_return_address: rawptr,
		loc: runtime.Source_Code_Location,
	) {
		spall._buffer_begin(&spall_ctx, &spall_buffer, "", "", loc)
	}

	@(instrumentation_exit)
	spall_exit :: proc "contextless" (
		proc_address, call_site_return_address: rawptr,
		loc: runtime.Source_Code_Location,
	) {
		spall._buffer_end(&spall_ctx, &spall_buffer)
	}
}


build :: proc(entry_point: string, backend_id: string = "c") {
	when ENABLE_PROFILE {
		spall_ctx = spall.context_create("kerrek.spall")
		defer spall.context_destroy(&spall_ctx)

		buffer_backing := make([]u8, spall.BUFFER_DEFAULT_SIZE)
		defer delete(buffer_backing)

		spall_buffer = spall.buffer_create(buffer_backing, 1)
		defer spall.buffer_destroy(&spall_ctx, &spall_buffer)

		spall.SCOPED_EVENT(&spall_ctx, &spall_buffer, #procedure)
	}

	tick_start := time.tick_now()

	resolver_alive := true
	res: resolver.Resolver
	resolver.init(&res)
	defer if resolver_alive {
		resolver.destroy(&res)
	}

	tick_after_init := time.tick_now()

	entry_pkg, load_err := resolver.load_package(&res, entry_point, file_as_package = true)
	diagnostics.report_and_exit()
	if load_err != .OK {
		os.exit(1)
	}

	tick_after_load := time.tick_now()

	tu, sem_err := analysis.build_hir(&res, entry_pkg)
	diagnostics.report_and_exit()
	if sem_err != .OK {
		os.exit(1)
	}

	resolver.destroy(&res)
	resolver_alive = false

	tick_after_hir := time.tick_now()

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

	tick_after_mir := time.tick_now()

	backend, err := c_backend.create(entry_point, nil)
	assert(err == nil)
	defer c_backend.destroy(backend)
	err = c_backend.output(backend, &mod)
	assert(err == nil)

	tick_build_done := time.tick_now()

	{
		tbl: table.Table
		table.init(&tbl)
		defer table.destroy(&tbl)

		table.padding(&tbl, 1, 1)

		total_time := time.tick_diff(tick_start, tick_build_done)
		initialization := time.tick_diff(tick_start, tick_after_init)
		parsing := time.tick_diff(tick_after_init, tick_after_load)
		semantic_analysis := time.tick_diff(tick_after_load, tick_after_hir)
		lowering := time.tick_diff(tick_after_hir, tick_after_mir)
		backend := time.tick_diff(tick_after_mir, tick_build_done)

		total_seconds := time.duration_seconds(total_time)

		table.caption(&tbl, "build timing statistics")
		table.header(&tbl, "", "time taken", "%time")
		table.row(
			&tbl,
			"initialization",
			initialization,
			table.format(
				&tbl,
				"%.1f%%",
				100 * time.duration_seconds(initialization) / total_seconds,
			),
		)
		table.row(
			&tbl,
			"parsing",
			parsing,
			table.format(&tbl, "%.1f%%", 100 * time.duration_seconds(parsing) / total_seconds),
		)
		table.row(
			&tbl,
			"semantic analysis",
			semantic_analysis,
			table.format(
				&tbl,
				"%.1f%%",
				100 * time.duration_seconds(semantic_analysis) / total_seconds,
			),
		)
		table.row(
			&tbl,
			"ir generation",
			lowering,
			table.format(&tbl, "%.1f%%", 100 * time.duration_seconds(lowering) / total_seconds),
		)
		table.row(
			&tbl,
			"backend",
			backend,
			table.format(&tbl, "%.1f%%", 100 * time.duration_seconds(backend) / total_seconds),
		)
		table.row(&tbl, "-=TOTAL=-", total_time, "100%")

		for r in 1 ..= 6 {
			table.set_cell_alignment(&tbl, r, 1, .Right)
			table.set_cell_alignment(&tbl, r, 2, .Right)
		}
		table.set_cell_alignment(&tbl, 6, 0, .Center)

		table.write_decorated_table(os.to_writer(os.stderr), &tbl, TABLE_CHARS)
	}
}


TABLE_CHARS :: table.Decorations {
	"┌",
	"┬",
	"┐",
	"├",
	"┼",
	"┤",
	"└",
	"┴",
	"┘",
	"│",
	"─",
}
