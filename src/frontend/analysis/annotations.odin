package analysis

import "core:slice"

import "../../common"
import "../../common/exact"
import "../../util"
import "../ast"
import "../diagnostics"
import "../hir"
import "../resolver"

process_annotations :: proc(
	ts: ^Translation_State,
	src: []^ast.Annotation,
	scope: resolver.Scope,
	handle_builtin: Builtin_Annotation_Handler = nil,
	caller_data: rawptr = nil,
) -> (
	[]^hir.Annotation,
	bool,
) {
	all_ok := true
	annotations := make([dynamic]^hir.Annotation, 0, len(src), ts.output.allocator)

	for annotation in src {
		resolved := resolve(ts, scope, annotation.base)

		#partial switch anno in resolved {
		case ^resolver.Builtin:
			if anno.kind == .Annotation {
				if handle_builtin != nil {
					all_ok &&= handle_builtin(ts, annotation, scope, anno.name, caller_data)
				}
			} else {
				diagnostics.emit(
					.Invalid_Annotation_Name,
					annotation.base.span,
					"builtin '%s' is not an annotation",
					anno.name,
				)
			}

		case ^resolver.Annotation:
			// TODO: process more meaningfully
			anno_hir := new(hir.Annotation, ts.output.allocator)
			anno_hir^ = {
				span       = annotation.span,
				definition = anno.hir,
				args       = {},
			}
			append(&annotations, anno_hir)

		case:
			diagnostics.emit(
				.Invalid_Annotation_Name,
				annotation.base.span,
				"'%s' is not an annotation",
				annotation.base,
			)
		}
	}

	shrink(&annotations)
	return annotations[:], true
}

Builtin_Annotation_Handler :: #type proc(
	ts: ^Translation_State,
	src: ^ast.Annotation,
	scope: resolver.Scope,
	name: common.Identifier,
	data: rawptr,
) -> bool
