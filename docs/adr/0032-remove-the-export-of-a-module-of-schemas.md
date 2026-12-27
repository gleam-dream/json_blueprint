# Remove the export of a module of schemas

<a id="adr-0032"></a>

- **Decision.** The internal functions that wrote a module of schemas on its own are removed, with the runtime helpers and tests that only they used. The part that writes one schema as a Gleam expression stays, because both generators use it.
- **Problem.** [ADR-0008](0008-development-time-source-generation.md#adr-0008) kept this export as an internal experiment. No generator, consumer or document called it, and it was maintained and tested beside the two paths that write the same expression.
- **Alternatives.** Publishing the export adds a third form of generated code with no known user.
- **Consequences.** No public function changes, and generated modules are the same text. Git holds the removed code.
- **Supersedes.** The sentence of [ADR-0008](0008-development-time-source-generation.md#adr-0008) that keeps schema materialization as a distinct internal experiment.
- **Evidence.** `test/schema_materialization_test.gleam` and the generated-code checks of the gate.
