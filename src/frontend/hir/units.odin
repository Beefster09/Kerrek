package hir

import "../units"

Base_Unit :: struct {
	using _:     _Symbol_Header,
	annotations: []^Annotation,
}

Realized_Unit :: union {
	units.Compound_Unit,
	Indeterminate_Unit,
}

Indeterminate_Unit :: enum {
	Flexible,
	No_Unit,
}
