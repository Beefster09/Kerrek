# Facts and Capabilities

## Capabilities

Capabilities summarize things about the current state of the program and when certain data accesses and function calls are allowed.

Some example use cases:
- Functions that can only be called during certain phases of a game update loop
- Functions that should only be called if the request's current user is an admin

## Facts

Facts describe currently known invariants and properties about a particular piece of data without having to create distinct types for each phase the data might be in or defensively validate because you're not sure. Facts on a value/type accumulate throughout a function scope using definite branch analysis.

Some example use cases:
- Marking that data has been validated
- Marking a string as sanitized e.g. for SQL queries
