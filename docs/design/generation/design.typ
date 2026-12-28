#import "../.render/designlib.typ": *
#let title = [Source generation]
#let accent = "violet"
#let body = [
  #section(title: "Foundation", lead: [A development tool returns reviewable Gleam source for the codec of an existing native type. The application build owns writing, formatting and compiling that source.], body: [
    #goal(title: "Generate reviewable codec source")[A caller-authored typed definition produces Gleam source that compiles to a codec with the behavior of the public combinators.]
    #invariant(title: "Generation never discards a supported constraint", enforcement: "partial")[Descriptions, exact bounds, requiredness, and wire names survive lowering. A shape the generator cannot lower returns a located failure instead of a weaker codec.]
    #invariant(title: "A failed generation returns no module", enforcement: "mechanism")[Invalid names, name collisions, and unsupported shapes return a typed failure. No partial source is returned, and generation performs no file effect.]
    #principle(title: "Keep generation out of application runtime")[Generated applications depend on the contracts runtime and their compiled source. The caller writes each native type; no type is made from a schema. #adr(34)]
    #points(
      [The generator shares the json_blueprint package with the runtime; its placement is recorded in #adr(8). Contracts supplies the codec, schema, and runtime helpers that generated source uses, as declared in #lnk("../../CONTEXT-MAP.md")[the context map].],
    )
  ])

  #pagebreak(weak: true)
  #pending-ledger(
    pending-entry(title: "Wider typed generation is not designed", kind: "build", since: "2026-10-08", adr: [#adr(8)])[Exact numbers, tagged unions, format sets (codec.formats, #adr(23)), shared and recursive definitions, type aliases, and a general command-line workflow are outside generation. Formatter integration and upgrade fixtures remain tooling work beyond the consumer integration tests.],
  )

  #pagebreak(weak: true)
  #section(title: "System at a glance", lead: [The generator lowers a definition to source. It returns a module and starts no process.], body: [
    #diagram(altitude: "L3", viewpoint: "dataflow", title: "Generator and output", caption: [The generator runs at build time. Generated source uses specialized typed functions, with shared contracts-runtime admission and conversion helpers.], flow: "top-to-bottom", nodes: (
      (id: "typed", label: "Typed-definition generator", kind: "component", tint: "violet"),
      (id: "materializer", label: "Schema materializer", kind: "component", tint: "violet"),
      (id: "output", label: "Generated module", kind: "value-object", tint: "violet"),
      (id: "runtime", label: "Contracts runtime", kind: "bounded-context", tint: "teal"),
    ), edges: (
      (from: "typed", to: "runtime", relation: "dependency", label: "codec constructors, internal helpers"),
      (from: "materializer", to: "runtime", relation: "dependency", label: "schema tree helpers"),
      (from: "typed", to: "output", relation: "dataflow", label: "returns source"),
      (from: "typed", to: "materializer", relation: "dependency", label: "schema expression, name checks"),
    ))
  ])

  #section(title: "Source generation", lead: [A development tool returns reviewable source. Runtime document loading never constructs a new native type.], body: [
    #subsection(title: "Typed-definition generator")[
      #answers(title: "Codegen definition boundary", responsibility: [Lower a typed definition to a standalone Gleam module with matching runtime behavior.], interface: [json/blueprint/codegen: Definition, named_mapping, enum_variant, runtime, compile.], interactions: [The runtime codec is checked before lowering. Generated source uses runtime internal/generated helpers under the generated-helper compatibility contract.], invariants: [Names/references are explicit. Runtime conversion does not invoke generation.], failure: [CompileError preserves invalid names/references/imports, invalid definitions, unavailable schemas, unsupported constructors, and native-number restrictions.])
      #entity(id: "generation-definition", title: "Definition(a)", description: [Immutable source-lowering definition whose native type belongs to the compiled caller.], kind: "value-object", owner: "Source generation", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
        #attribute(name: "Runtime and source model", type: "Codec(a) × native type expression × lowering function", provenance: "derived")[Definition constructors compose a runtime codec and source instructions. Source names remain explicit input where functions cannot be inspected.]
        #relates(cardinality: "1 : 1")[Definition retains exactly one runtime codec. Its properties and mappings may retain multiple child definitions.]
      ]
      #md-table(3, (
        [Build value], [Owned data], [Invariant and failure],
        [Properties(r, a)], [Record builder, type expression, names, property lowering], [Duplicate names fail definition checking; object closes the accumulated fields],
        [Mapping(a, b)], [Two runtime functions and two source references], [Source forms validate; callback/reference behavioral equality remains caller-owned],
        [EnumVariant(a)], [Wire label, native value, source constructor reference], [Reference syntax checks before admission; enum definition checks label/value uniqueness],
        [GeneratedModule], [Relative path and content], [No file is written automatically],
      ))
      #points(
        [#term("term-codegen-definition") carries a Codec(a), a native type expression, and lowering instructions. Properties combines typed required/optional fields for a closed object. Mapping joins runtime functions with explicit qualified references because Gleam cannot recover source names from closures.],
        [Supported definitions are string, int, number, bool, integer ranges, pair, list, nullable, finite string enum, required/optional properties, object, imap with named_mapping, and descriptions. A definition can exist at runtime while its native generated path is unsupported; compile refuses exact-number forms lacking supported native lowering with NativeNumberUnsupported.],
        [compile validates module path and accessor name, parses native type references, lowers the definition, checks native support and import agreement, then returns a #term("term-generated-module"). The result contains the relative .gleam path and the content. #adr(27)],
        [Generated schema helpers trust generator-checked trees. Direct caller construction through internal tree helpers bypasses ordinary schema admission and owns the resulting invariants.],
        [Qualified callback/constructor names and type/import references are validated as source forms. Compilation checks referenced function types; same-typed callbacks paired with different source references remain a caller trust boundary. Parity tests must compare interpreted and generated behavior.],
        [A generated module exports Value encode/decode, strict text encode/decode, a schema accessor, and a codec accessor. Its text decoder calls codec.decode_json on the codec accessor, so text has one parser: the shared strict parser with the default byte and depth bounds. The codec accessor registers specialized text encoding and typed decoding of that parser's native tree. Strict admission retains duplicate-key rejection, Unicode validation, exact numeric evidence and both bounds before invoking typed callbacks; codec.decode_json_with_limits selects other bounds. The functions that read fields take the members as an opaque value and ask for a field by name, so the shared helpers choose the search and the time grows with the number of fields. #adr(33) Generated modules do not import gleam/dynamic, so an output type from that module is named by a mapping reference into it. #adr(16), #adr(20)],
        [The typed generator emits specialized functions directly from its lowering model. It neither rewrites emitted source nor introduces another parser. Generated schema structure avoids rediscovering the definition; schema JSON is still rendered when requested. Codec accessors construct immutable wrappers without a global cache. A wrapper refers to module functions and literal schema structure and captures no child codec, so a generated codec stays small to send to another process.],
        [Ordinary codec.encode_json and codec.decode_json use the registered fast paths. Enclosing an existing generated codec in an ordinary map or container preserves behavior and direct child decoding, but text encoding uses the ordinary Value path. Generate the complete definition to specialize its whole text encoder. A generated object codec can be a field or collection element, but cannot add its fields to another record. Extending a record requires an ordinary record codec.],
        [Generated conversion follows runtime results, field paths and conversion callback order for supported definitions with faithful named mappings. Mappings must be pure: callback counts during schema and known-field discovery are not equivalent. Value decoding checks declared fields before unused or repeated members; strict text parsing rejects duplicates before typed callbacks.],
        [A generated enum encoder is a case over the listed constructors with no catch-all, so Gleam checks exhaustiveness: a definition that leaves out a constructor of its native type produces source that does not compile, instead of failing when a value reaches the missing constructor. #adr(24) Generated modules import the standard JSON package, so a consuming package declares it as a direct dependency.],
        [Generation returns source only. The caller owns file writing, formatting, compiling, reviewing, committing generated output, and drift checks. Package internal/generated helper names/signatures consumed by checked-in output change only through a breaking change to the package; internal marking alone does not eliminate that compatibility obligation.],
        [Sources: #lnk("../../../src/json/blueprint/codegen.gleam")[generator], #lnk("../../../src/json/blueprint/internal/generated.gleam")[runtime helper contract], #lnk("../../../test/compiled_codec_test.gleam")[compiled source fixtures], and #lnk("../../../README.md")[build workflow]. #adr(8) records ownership.],
      )
    ]
    #subsection(title: "Schema materialization")[
      #points(
        [The internal materializer writes the expression that implements #term("term-schema-materialization"): it reconstructs checked schema structure without constructing codec callbacks. The typed-definition generator uses it, with its checks of module and accessor names and its escaping of labels as data.],
        [A generated schema function may allocate a schema tree on each call. It establishes no constant-evaluation or constant-time lookup guarantee.],
        [Lowering emits supported tree constructors and preserves descriptions, child schemas, property requiredness, and variant payload presence. Unknown or unsupported structure returns a located MaterializationError rather than dropping constraints.],
        [Sources: #lnk("../../../src/json/blueprint/codegen/internal/schema_materialize.gleam")[materializer] and #lnk("../../../test/schema_materialization_test.gleam")[schema materialization evidence].],
      )
    ]
    #subsection(title: "Generated parity and verification")[
      #behavior(title: "A specialized codec preserves runtime conversion", level: "boundary", area: "Typed generation")[
        #given[A supported typed definition has pure named callbacks that agree with their runtime functions.]
        #when[An application replaces its runtime codec with the compiled generated codec for value, text or schema operations.]
        #then[Value and strict JSON conversion preserve accepted values, failures and paths, optionality, and conversion callback order.]
        #then[Strict JSON admission rejects duplicate names, malformed JSON and invalid Unicode before typed callbacks under the same byte policy; numeric projection uses the same exact evidence.]
        #then[Schema queries preserve the definition's supported structure and constraints.]
      ]
      #points(
        [The package gate formats regenerated source and compares it with the retained modules. Generated fixture tests compile those modules, compare schema bytes and behavior, and run both targets. Named mapping references need parity evidence beyond source type checking.],
        [The #lnk("../../../examples/codegen/README.md")[separate consumer] generates a fixed queue payload from a typed definition whose enum names every constructor. That definition refers to the application's native types, so it and its runner are development modules of the consumer. The #lnk("../../../scripts/check-codegen-consumer.sh")[consumer check] works in a disposable copy: it requires the regenerated module to equal the committed one, builds with warnings as errors and runs the consumer tests on both targets, and compiles a production copy without development dependencies.],
        [Benchmarks of codec construction and conversion are observations rather than semantic limits. #adr(10) records the method and the accepted findings.],
      )
    ]
  ])
  #pagebreak(weak: true)
]
