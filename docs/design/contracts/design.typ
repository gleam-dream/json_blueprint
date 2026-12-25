#import "../.render/designlib.typ": *
#let title = [JSON contracts]
#let accent = "teal"
#let body = [
  #section(title: "Foundation", lead: [One definition supplies typed conversion and an inspectable JSON contract.], body: [
    #goal(title: "Describe schema-aware data once")[Applications retain one #term("term-codec") for JSON conversion, schema publication, and schema-aware composition. Runtime schema documents produce contracts for wire validation.]
    #goal(title: "Reject hostile input within explicit bounds")[Strict text admission retains exact numbers and duplicate-key evidence. A byte bound and a nesting-depth bound apply by default, and a trusted caller removes them explicitly; consumers own numeric policies and any policy over decoded structure.]
    #invariant(title: "Every text decoder parses within the default bounds", enforcement: "mechanism")[Codecs and generated modules decode text only through the strict parser, so the default byte and depth bounds apply to every text decoder the package offers. The legacy decoders that parsed with gleam/json behind a byte check alone are removed.]
    #invariant(title: "Number comparison preserves mathematical value", enforcement: "mechanism")[#term("term-exact-number") comparison and integrality never pass through Float. Native construction and projection check target representation limits.]
    #invariant(title: "A witness retains the value that was validated", enforcement: "mechanism")[A #term("term-validated-value") retains an immutable value and the accepting normalized schema. A replacement value requires another validation.]
    #invariant(title: "Unknown schema never becomes inferred schema", enforcement: "mechanism")[A custom codec without a schema reports UnknownSchema. Every enclosing schema query propagates that absence.]
    #invariant(title: "Record decoding rejects extra and repeated fields", enforcement: "mechanism")[Closed record decoding rejects unknown members and repeated members. Strict text admission rejects repeated keys before native decoding.]
    #principle(title: "Keep wire acceptance separate from native projection")[A schema may accept an exact value that a requested native type cannot represent. Callers distinguish schema rejection, parse rejection, and native conversion failure.]
    #principle(title: "Keep callback ownership explicit")[Caller mappings own their laws and application checks. A retained schema does not certify a callback's inverse, purity, or encoding behavior.]
    #principle(title: "Encoding fails with a typed error")[Encoding returns a Result. A value the codec cannot write is an EncodeError with the path and the rule, so a caller can turn it into its own error or set the value aside. Neither an error nor a panic message carries the value. A mistake visible in the definition alone is refused where the codec is defined, as a definition mistake, rather than when a value reaches it.]
    #principle(title: "A format changes readers first")[A codec reads every format it ever wrote and writes the latest. A new format reaches every reader, including partners that validate against the published schema, before any writer writes it, and a value read in a format is written back in that format. Record schemas stay closed.]
    #principle(title: "A codec writes only what it reads back")[A value outside a codec's own invariant is refused when it is encoded, with an EncodeError at its path, rather than written as a document the same codec refuses, which would surface the defect on read, far from its cause.]
    #points(
      [Ownership and finite support are recorded in #adr(1). Number policy is recorded in #adr(2). Native admission supersedes #adr(3) in #adr(14); #adr(19) supersedes its byte-only default with byte and depth bounds on by default. #adr(20) removes the legacy decoder API that #adr(7) froze. #adr(21) extends the finite profile of #adr(1) to accept and ignore annotation keywords. #adr(22) made encoding total; #adr(24) supersedes it, keeping encoding fallible with the definition-time checks and a contract value codec over validated values, which amends the encoding contract of #adr(6). #adr(23) adds format sets, so a format changes readers first without dropping what a reader does not write yet.],
    )
  ])

  #pagebreak(weak: true)
  #pending-ledger(
    pending-entry(title: "Broader schema families need concrete contracts", kind: "build", since: "2026-09-20", adr: [#adr(1)])[String constraints, broader numeric and collection constraints, overlapping alternatives, numeric enums, aliases, and recursive references are outside the profile. Their limits, annotation policies, and validation rules are undefined; see Unsupported schema families.],
    pending-entry(title: "Consumer evolution policies need explicit contracts", kind: "ruling", since: "2026-10-25")[Prioritize optional unknown-field handling, dictionaries, basic string/list lengths, one-sided numeric bounds, configurable union envelopes and local recursive references. Before implementation, define accepted input versus emitted output, retention of extra fields, schema projection and reference identity. The current strict defaults remain in force. Recursive data has no codec form; applications read it from a parsed Value (#adr(20)).],
    pending-entry(title: "Keep numerical oracle scope separate from projection", kind: "verify", since: "2026-09-20", adr: [#adr(2)])[The finite schema manifest compares Boolean acceptance for its selected cases. Broader numerical evidence must compare exact schema acceptance separately from native overflow, safe-integer refusal, and intentional Float rounding.],
  )

  #pagebreak(weak: true)
  #section(title: "System at a glance", lead: [One context owns values, schemas, typed codecs and contracts.], body: [
    #diagram(altitude: "L3", viewpoint: "runtime", title: "Runtime components", caption: [Arrows declare call and dependency direction.], flow: "top-to-bottom", nodes: (
      (id: "codec", label: "Typed codecs", kind: "component", tint: "teal"),
      (id: "contract", label: "Runtime contracts", kind: "component", tint: "teal"),
      (id: "value", label: "Value parser / renderer", kind: "component", tint: "teal"),
      (id: "number", label: "Exact number kernel", kind: "component", tint: "teal"),
    ), edges: (
      (from: "codec", to: "value", relation: "call", label: "strict text and bridges"),
      (from: "contract", to: "codec", relation: "dependency", label: "schema / error vocabulary"),
      (from: "contract", to: "value", relation: "call", label: "schema text admission"),
      (from: "value", to: "number", relation: "call", label: "exact tokens / projection"),
      (from: "codec", to: "number", relation: "call", label: "bounds / native conversion"),
    ))
    #points(
      [Work is bounded only at the declared admission surfaces. A manually constructed Value, a caller callback, schema discovery, rendering, and validation have no additional timer or allocation quota.],
    )
  ])


  #section(title: "Whole model", lead: [All package-owned domain values are immutable. Schema identity is structural; native types remain caller-owned.], body: [
    #diagram(altitude: "L3", viewpoint: "domain-model", title: "Values and acceptance evidence", caption: [The diagram shows ownership and data relationships. Validation creates another immutable value; it does not mutate the input or register a global identity.], flow: "top-to-bottom", nodes: (
      (id: "number", label: "Number", kind: "value-object", tint: "teal"),
      (id: "value", label: "Value", kind: "value-object", tint: "teal"),
      (id: "codec", label: "Codec(a)", kind: "value-object", tint: "teal"),
      (id: "schema", label: "Schema", kind: "value-object", tint: "teal"),
      (id: "contract", label: "Contract", kind: "value-object", tint: "teal"),
      (id: "witness", label: "ValidatedValue", kind: "value-object", tint: "teal"),
    ), edges: (
      (from: "value", to: "number", relation: "dependency", label: "0..n numeric nodes"),
      (from: "codec", to: "value", relation: "dataflow", label: "encode / decode"),
      (from: "codec", to: "schema", relation: "dataflow", label: "0..1 available schema"),
      (from: "contract", to: "schema", relation: "dependency", label: "1 normalized schema"),
      (from: "witness", to: "value", relation: "dependency", label: "1 immutable value"),
      (from: "witness", to: "schema", relation: "dependency", label: "1 accepting schema"),
    ))
    #entity(id: "number", title: "Number", description: [Target-independent mathematical numeric value.], kind: "value-object", owner: "Wire values", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Normalized value", type: "SmallInteger | Decimal", provenance: "derived")[Small integers have at most 15 decimal digits. Other values carry sign, nonzero coefficient digits without leading or trailing zeros, and a decimal exponent; zero has one positive representation.]
      #relates(cardinality: "1 : 0..n")[Number may appear in Values and exact numeric schema bounds.]
    ]
    #entity(id: "value", title: "Value", description: [Ordered JSON tree that can retain duplicate-key evidence.], kind: "value-object", owner: "Wire values", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Kind and content", type: "Null | Bool | String | Number | Array | Object", provenance: "derived")[Parsing derives the content from admitted text. Public constructors also allow callers to supply content; those constructed values have no parse-admission proof.]
      #relates(cardinality: "1 : 0..n")[Arrays own ordered Values. Objects own ordered name/Value pairs; the raw Object constructor permits repeated names.]
    ]
    #entity(id: "schema", title: "Schema", description: [Checked finite structure with optional descriptions.], kind: "value-object", owner: "Typed codecs", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Checked structure", type: "Opaque Tree", provenance: "derived")[Codec discovery or document loading derives structure after checking definition invariants. A label or description mapping derives another Schema of the same structure and rechecks it. The public projection never exposes a constructor for unchecked structure.]
      #relates(cardinality: "1 : 0..n")[Property and variant records retain opaque child Schemas with exact name/requiredness and tag/payload associations.]
    ]
    #entity(id: "codec", title: "Codec(a)", description: [Compiled native conversion and discoverable schema capability.], kind: "value-object", owner: "Typed codecs", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Native directions", type: "a -> Result(Value, EncodeError); Value -> Result(a, DecodeError)", provenance: "authored")[Constructors compose directions; custom callbacks are supplied by the caller.]
      #attribute(name: "Definition and placeholder", type: "Deferred schema result; fn() -> a", provenance: "derived")[Definition discovery is computed on demand. This is not a promised cached or constant-time schema lookup.]
      #relates(cardinality: "1 : 0..1")[A codec supplies one Schema when known. Its type parameter a is supplied by the native program, never by runtime schema text.]
    ]
    #entity(id: "contract", title: "Contract", description: [Normalized schema retained independently of native callbacks.], kind: "value-object", owner: "Runtime contracts", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Normalized acceptance", type: "Finite Tree", provenance: "derived")[Normalization sorts properties, enum labels, and variants without changing associations. Equality for matching strips descriptions.]
      #relates(cardinality: "1 : 0..n")[Validation may produce multiple witnesses. A contract retains no callback, process identity, or native type.]
    ]
    #entity(id: "witness", title: "ValidatedValue", description: [Immutable acceptance evidence for one retained value.], kind: "value-object", owner: "Runtime contracts", domain: "JSON contracts", lifecycle: "immutable", tint: "teal")[
      #attribute(name: "Value and accepting schema", type: "Value × normalized Tree", provenance: "derived")[Only successful validation constructs the public witness. Matching a codec checks normalized schema structure before its native decoder runs.]
      #relates(cardinality: "1 : 1")[The witness retains exactly one value and one accepting schema; it cannot bless a modified value.]
    ]
    #points(
      [Value objects have no persistent identifiers, mutable state fields, commands that change them, or emitted domain events. There is no vacant or revoked state to model: replacement discards the previous value and requires fresh evidence.],
      [Sum types model Value, SchemaView, typed failures, and union construction. Products model errors with paths, properties, variants, parse locations, and generated source results. Numeric bounds and enum membership are refinements on accepted values.],
      [Limits are immutable caller-authored settings. Each setter retains its supplied value and keeps the other bound; `unlimited` sets neither. A nonpositive byte limit or a negative depth limit rejects every input.],
    )
  ])

  #section(title: "Wire values", lead: [This unit owns exact numbers, strict document admission, rendering, and explicit standard-JSON conversion.], body: [
    #answers(title: "Wire value boundary", responsibility: [Preserve exact JSON meaning while admitting complete documents within explicit resource limits.], interface: [number construction/projection; value.object, parse, parse_bits, to_string, to_json, decoder.], interactions: [Codecs and schema loaders use strict admission. Standard-JSON bridges accept another parser's precision and duplicate-key policy.], invariants: [No NaN or infinity is a Number. Checked object construction rejects repeated keys without converting the object to a map.], failure: [ParseError retains location and reason; numeric construction and projection have separate typed outcomes.])
    #subsection(title: "Exact numbers")[
      #points(
        [Number parsing accepts the JSON numeric grammar: optional minus, integer digits with no leading zero except zero itself, optional nonempty fraction, and optional signed nonempty exponent. Whitespace and a leading plus are invalid.],
        [Normalization removes coefficient zeros and adjusts the decimal exponent without expanding the value. Comparison first distinguishes signs, then decimal magnitude and significant digits. Mathematical integrality follows normalized coefficient/exponent, so 1.0e2 is an integer.],
      )
      #md-table(3, (
        [Operation], [Meaning], [Failure or target rule],
        [parse(token, limits)], [Exact normalized decimal], [InvalidSyntax, TokenTooLong, TooManySignificandDigits, ExponentOutOfRange],
        [from_int / to_int], [Checked exact native integer conversion], [Erlang bignums; JavaScript safe integers only; projection has an output-digit bound],
        [from_float / to_float], [Shortest roundtrip decimal / nearest binary64], [Nonfinite input or overflow rejects; tiny nonzero numbers may round to zero],
        [from_float_exact / to_float_exact], [Exact binary rational / exact mathematical binary64 equality], [Overflow, underflow, inexactness, or invalid candidate remain distinct],
      ))
      #points(
        [Default Number limits are 1,024 token bytes, 800 significant digits as written, and normalized exponent magnitude 1,200. They admit finite binary64 decimal expansions, including subnormals. On JavaScript, written and normalized exponents and comparison magnitude must also fit exact native integer representation; an unrepresentable value is refused even when caller-selected limits allow it. Token and digit limits below one reject every token; a negative exponent bound rejects nonzero values.],
        [Native Int construction cannot recover precision already lost before the JavaScript boundary. The unsafe value is rejected even when a host has rounded it to another integer.],
      )
      #behavior(title: "Exact decimal survives comparison", level: "boundary", area: "Exact numbers")[
        #given[The numbers 1.2300e2 and 123 were admitted within number limits.]
        #when[The application compares them.]
        #then[The result is equality without binary rounding.]
      ]
      #points(
        [The decimal 0.1 can project through the rounded conversion. Exact projection rejects it as FloatInexact; 0.5 projects exactly. Sources: #lnk("../../../src/json/blueprint/number.gleam")[number implementation] and #lnk("../../../test/number_test.gleam")[target and numeric cases].],
      )
    ]
    #subsection(title: "Strict document admission")[
      #points(
        [Text parsing checks UTF-8 byte size before allocating the document tree. On JavaScript, a raw unpaired UTF-16 surrogate then fails with InvalidUnicodeScalar before UTF-8 conversion can replace it. Native host-string diagnostics have an unavailable location. Byte parsing additionally reports the first invalid UTF-8 byte. A valid document has exactly one root value followed only by JSON whitespace; trailing content rejects.],
        [Erlang uses OTP JSON hooks to reject duplicate names and retain exact integer values and decimal tokens. Built-in codecs decode the native tree directly; custom Value callbacks convert only their subtree. JavaScript uses native JSON.parse with numeric source retention, then scans original text for decoded duplicate names and malformed escaped surrogate pairs. Native parsing allocates the complete host tree before that scan. JavaScript runtimes without reviver numeric source text return UnsupportedRuntime, and so does a document in which the runtime withholds it for one number. There is no portable parser fallback.],
      )
      #md-table(3, (
        [Bound], [Default], [Change],
        [Input bytes], [1,048,576], [with_max_bytes],
        [Nesting depth], [128], [with_max_depth],
      ))
      #points(
        [A root that is not an array or object has depth 0 and each enclosing array or object adds one level. A document over a bound is refused as a limit failure before a Value tree or typed result exists. The depth bound exists because every function that walks a parsed value recurses once per level; the byte bound also bounds the number of values. `unlimited` removes both bounds for trusted text.],
        [There is no numeric-token admission bound, streaming admission or request-wide time budget. The caller has already allocated input text; byte admission is not a heap quota. Consumers own any further structural policy.],
        [String admission validates escapes and surrogate pairing. Literal control characters, malformed escapes, and unterminated strings reject. Object duplicate detection compares decoded names, so escaped equivalent names collide.],
        [Erlang object members follow native map order. JavaScript follows Object.keys order, placing array-index names before other names. Arrays retain input order. Value conversion copies strings so small retained values do not retain the complete source binary.],
        [Native syntax, duplicate and JavaScript raw Unicode-scalar errors have an unavailable location, represented by zeroes; their description does not invent a source position. Malformed escaped surrogates report NativeSyntax. Native grammar and numeric admission can precede duplicate rejection on multiply-invalid input. A malformed document reports its syntax failure before the depth bound on both targets; duplicate and depth failures in one document can report either, depending on the target. Public parse errors retain no input text. Syntax validation completes before typed callbacks run.],
      )
      #behavior(title: "Unsupported JavaScript runtimes refuse strict parsing", level: "boundary", area: "Strict admission")[
        #given[The JavaScript runtime does not provide numeric source text to JSON.parse revivers, for any number or for one number in the document.]
        #when[The application parses valid JSON within its byte bound through a strict text or byte entry point.]
        #then[Parsing returns UnsupportedRuntime without invoking typed callbacks or silently rounding numbers.]
      ]
      #behavior(title: "The parser refuses repeated names", level: "boundary", area: "Strict admission")[
        #given[A document repeats the same decoded member name in one object.]
        #when[The application parses the document.]
        #then[Parsing fails with DuplicateObjectKey and returns no parsed tree.]
      ]
      #behavior(title: "Host text cannot silently replace malformed Unicode", level: "boundary", area: "Strict admission")[
        #given[JavaScript input text contains a raw unpaired surrogate and is within its byte bound.]
        #when[The application parses the text through the strict entry point.]
        #then[Parsing fails with InvalidUnicodeScalar and an unavailable native location without retaining source text in the error.]
      ]
      #points(
        [#adr(15) records JavaScript native hybrid admission. #adr(14) records byte-only native admission and supersedes the independent limits in #adr(3). #adr(19) records the default depth bound. Source: #lnk("../../../src/json/blueprint/value.gleam")[value parser]. #lnk("../../../test/bounded_parsing_test.gleam")[admission tests] and #lnk("../../../test/value_parse_test.gleam")[grammar cases] cover the boundary. Benchmark observations are not hard heap quotas.],
      )
    ]
    #subsection(title: "Rendering and standard JSON bridges")[
      #points(
        [to_string emits compact JSON, escapes strings, and preserves ordered members. It does not normalize object order or reject duplicate members supplied through raw Object construction. Rendering has no independent byte bound.],
        [value.to_json first tries an exact native integer within 400 output digits, then a finite Float whose shortest roundtrip decimal compares equal to the Number. It returns the offending Number if no exact rendered standard-JSON form exists. This bridge criterion differs from exact binary64 equality: decimal 0.1 has an exact printed JSON form despite an inexact binary representation.],
        [codec.to_json retains the offending numeric node's Field/Index path as UnrepresentableNumber. Applications propagate that Result before entering APIs that require an infallible JSON encoder; replacing failure with null changes application data.],
        [value.decoder and codec.decoder consume a native parser's output. That parser owns size, duplicate names, member order, and already-rounded numeric precision. These bridges cannot restore discarded evidence or enforce strict text limits retroactively.],
        [Sources: #lnk("../../../src/json/blueprint/value.gleam")[rendering and bridge implementation] and #lnk("../../../test/value_test.gleam")[bridge cases].],
      )
    ]
  ])

  #section(title: "Typed codecs", lead: [This unit composes bidirectional conversion for caller-owned native types and discovers the supported schema.], body: [
    #answers(title: "Codec boundary", responsibility: [Encode and decode native a using one retained definition and known wire shape.], interface: [Primitive codecs, collection codecs, record and union builders, mapping, custom, recursive, encode/decode, schema, placeholder.], interactions: [On both targets, strict text admission builds a native tree for direct built-in and generated decoding; custom callbacks convert their subtree to Value. Schema publication exposes an opaque schema for consumer admission.], invariants: [Built-in constructors preserve their declared wire shape. Unknown child schema propagates through every enclosing schema query. On Erlang, a codec's #term("term-flat-size") equals its #term("term-in-heap-size") apart from sharing inside the caller's own values, one reference per union variant held by the variant and by its tagging function or tagged value, and module literals, which a copy does not copy.], failure: [Encode and decode failures return path and Reason; neither names the value. Source definition mistakes panic where they are made, and those inside a record at its first use; the try functions return DefinitionError for loaded data. A value tagged by a tagging function or tagged value from another union or format set panics when encoded, and schema cannot see it.])
    #points(
      [Each input a combinator receives (child codecs, a record's block and getters, enum variants, bounds, caller callbacks) is referenced once by the codec's stored terms, through one stored closure per combinator that builds the codec's operations each time they are needed; a union variant also keeps its tag and its identity. Operations are rebuilt per use and per element: a list of records rebuilds each record's field operations for every element, while input-free leaves return constant operations. Union-heavy conversion therefore allocates more short-lived memory than records of prebuilt closures did, in exchange for a copy that holds every input once. #adr(18)],
      [Derived data that grows with the inputs, such as an enum's label list, may replace them but is never kept beside them; it is derived inside the operation that needs it, so a codec keeps no cache. Fixed-size derived data, such as integer bounds, digit counts and whether a codec accepts null, is computed once when a combinator is built and shares no subterm with an input. Copy-size tests check every public function of the package that returns a codec, and a completeness check fails when one has none. The #lnk("../../../test/codec_probe.gleam")[codec probe] pins results, errors, paths, schemas and the order and number of caller callbacks; its expected lines change only with a named design change.],
    )
    #subsection(title: "Constructor acceptance")[
      #md-table(3, (
        [Constructor], [Native and JSON shape], [Acceptance and encoding rule],
        [string / bool], [String / Bool], [Exact JSON type; placeholder empty string / false],
        [int], [Native Int / mathematical integer], [Both directions require at most 800 digits, counting the exponent, and target safety; a longer encoded integer returns ExpectedInt, an unsafe JavaScript integer returns UnsafeInteger],
        [float], [Float / number], [Decode nearest binary64, refuse overflow; encode shortest roundtrip decimal],
        [number], [Number / number], [Exact passthrough without native projection],
        [integer_between], [Int / bounded mathematical integer], [Inclusive safe-native bounds; projection digits derive from bounds],
        [number_between], [Number / bounded number], [Inclusive exact comparisons],
        [string_enum], [Caller value / bare string label], [Nonempty unique labels and unique native values; exact case-sensitive labels],
        [pair], [`#(a, b)` / two-element array], [Exact length; failures retain index 0 or 1],
        [list], [List(a) / array], [Decode and encode each item with its zero-based index],
        [nullable], [Option(a) / null or inner], [None is null; the inner codec's JSON cannot be null; a custom inner codec without a schema that encodes Some as null returns NullInsideNullable],
        [value], [Value / any], [Identity conversion with AnySchema; text admission still applies],
        [record], [Caller record / closed object], [Every declared field and no other; a record without fields is the empty object],
        [recursive], [a / the inner codec's JSON], [Opens the inner codec when a value reaches it or the schema is asked for; has no schema],
      ))
      #points(
        [Generated codecs may register a specialized text encoder and native-tree decoder through the internal registration seam, which carries the generated-helper compatibility contract. Ordinary codec operations dispatch to those functions; composing a new ordinary container or mapping retains Value encoding semantics rather than propagating the text shortcut. The generation context owns emitted source. #adr(16)],
        [A codec's accepted native domain can be narrower than its schema. Native Int digit limits and Float overflow are projections, not mathematical schema constraints. try_map may impose application checks that its preserved schema cannot express.],
        [For caller-authored mappings, a successful encode/decode roundtrip is a caller law. The type system proves neither inverse mappings nor equality to a schema language.],
        [DefinitionError distinguishes duplicate names/tags, empty union/enum, duplicate enum native values, reversed bounds, unsafe JavaScript integer bounds, a nullable around a codec whose JSON can be null, an empty or overlapping format set, and a check that reports at a name no field has. Diagnostics name definition data rather than untrusted input. #adr(29)],
      )
      #behavior(title: "A definition mistake stops where it is made", level: "boundary", area: "Constructor acceptance")[
        #given[A wrong enum, bound, union, format set or nullable, written in the source.]
        #when[The application calls the constructor.]
        #then[The call panics with a message that names the mistake, before any value or document is seen.]
        #then[The try functions for enums, bounds, nullable and format sets return the DefinitionError instead, for loaded data such as labels or the codec of a loaded contract. A caller that loads field names or union tags checks them for repeats first.]
      ]
      #behavior(title: "A mistake inside a record stops at its first use", level: "boundary", area: "Constructor acceptance")[
        #given[A record whose block repeats a field name, checks at no field, or holds a wrong constructor.]
        #when[The application converts through the record, or through a codec that opens it, or asks for the schema.]
        #then[The program panics whatever the document holds, and the message of a mistake in the record's own fields or checks names the record's fields. A union opens only the selected variant's record, and schema opens every record, also inside recursive up to its limit of openings.]
      ]
      #behavior(title: "Encoding fails with a typed error", level: "boundary", area: "Constructor acceptance")[
        #given[A codec without a definition mistake and a native value it cannot write.]
        #when[The application encodes the value through encode, encode_json or to_json.]
        #then[Encoding returns an EncodeError with the path of the value and the Reason; neither it nor describe_encode_error contains the value.]
        #then[A pure caller can map the error into its own result, and a consumer can set the value aside, without catching a panic.]
      ]
      #behavior(title: "Integer encoding preserves its decoding domain", level: "boundary", area: "Constructor acceptance")[
        #given[A native integer longer than 800 digits, or on JavaScript an unsafe one, encoded through int.]
        #when[The application encodes it through that codec, ordinary or generated.]
        #then[Encoding returns ExpectedInt or UnsafeInteger rather than producing a value that the same codec cannot decode.]
        #then[Decoding bounds the value's digits, counting the exponent, so an exponent cannot expand a short token past 800 digits; explicit integer ranges retain their separate bound-derived digit domain.]
      ]
      #behavior(title: "A nullable cannot wrap a codec whose JSON can be null", level: "boundary", area: "Constructor acceptance")[
        #given[nullable wraps another nullable, value, a format set with a nullable format, or a custom codec whose schema admits null.]
        #when[The application calls nullable.]
        #then[The call panics with NestedNullable, because Some(None) and None would both be null.]
        #then[A custom codec without a schema and a recursive cannot be decided where they are defined; encoding Some whose inner JSON is null returns NullInsideNullable.]
      ]
      #points(
        [Sources: #lnk("../../../src/json/blueprint/codec.gleam")[constructors], #lnk("../../../test/codec_test.gleam")[codec cases], and #lnk("../../../test/api_control_test.gleam")[public failure handling].],
      )
    ]
    #subsection(title: "Record construction")[
      #points(
        [record opens the #term("term-record-builder") and build ends it. Each field hands over a #term("term-field-reader"), not a decoded value, and build uses the readers to make the caller's record. Getters are passed last with get:, so build fixes the native record type before record access is checked. #adr(28)],
        [A record's fields, bounds and labels cannot depend on a document, because no decoded value reaches the code that declares them; the compiler refuses such a program. So the schema is the shape that is enforced, and a document gives a value or an error, never another codec.],
        [Encoding runs the checks across fields, then reads each getter in declaration order and encodes that field. Decoding finds and decodes each named member in declaration order, refuses unused members, makes the record and runs the checks.],
        [verify checks a whole record in both directions and reports Custom at the field it names. Checks run in the order written. The schema does not describe them.],
        [A reader proves by the record's identity that the row it reads was decoded by its own record. The types refuse a reader of another record type; a reader of another record of the same type panics.],
        [The record's block runs once for each use of the codec, so the block, the function given to build and the checks must be pure. A codec that is costly to build belongs before the block. Schema discovery runs no getter and no check. It can run the function given to build, with placeholder values, when the codec holds a recursive, because it then also makes the codec's placeholder. Neither discovery nor arbitrary-width record processing promises constant time or linear time for all public definitions.],
        [Optional fields omit None and decode absence as None. Required fields reject absence. Explicit null is rejected by a nonnullable inner codec; nesting optional_field with nullable yields None, Some(None), and Some(Some(x)) for absence, null, and a value.],
        [Record decoding visits declared fields before it checks unused members. A missing or invalid declared field can therefore precede an extra/repeated member failure. Runtime contract validation checks all member names before property values; the two first-error orders need not coincide.],
      )
      #behavior(title: "An optional field preserves present null", level: "boundary", area: "Record construction")[
        #given[An optional field contains a nullable string codec.]
        #when[The application decodes an explicitly null field.]
        #then[The result for that field is Some(None).]
        #then[Re-encoding includes the field with null.]
      ]
      #points(
        [A record holds its block once, so a value bound before the block is copied once, whichever field uses it. The #lnk("../../CODEC-PRACTICE.md")[codec practice guide] states the consumer rules for sending codecs between processes. #adr(18)],
        [Mapping a whole record with try_map reports at the record root; verify reports at a field.],
        [#lnk("../../../test/refused")[The refused programs] are the ones that must not compile. The gate checks that they do not.],
      )
    ]
    #subsection(title: "Types that contain themselves")[
      #points(
        [recursive takes the function that makes a codec and calls it only when a value reaches the codec or its schema is asked for, so a record or a union can hold itself. The profile has no references, so such a codec has no schema and cannot describe a tool's input. Asking for the schema opens each inner codec once, at most 128 of them, so a mistake inside panics there instead of waiting for a value. A mistake behind more than 128 openings is not found; on JavaScript a closure made anew at each opening counts again each time. It then makes the codec's placeholder, so a union whose first variant needs the union itself panics there instead of at the first document that decoder refuses. The parser's depth bound limits how deep a document nests. #adr(28)],
        [Opening a record counts the records open around it, in the process on Erlang and in the module on JavaScript, and the count goes back when the record closes, also by a panic that a caller catches. It guards against a definition without an end, so it does not depend on the document.],
      )
      #behavior(title: "A record that contains itself stops", level: "boundary", area: "Types that contain themselves")[
        #given[A record's field uses the record's own codec without recursive.]
        #when[The application first encodes, decodes or describes through it.]
        #then[The program panics with a message that names recursive, and memory does not grow without end.]
        #then[A union outside any record that contains itself without recursive is not caught: its function calls itself before the library is reached.]
      ]
      #points(
        [Sources: #lnk("../../../test/recursive_test.gleam")[types that contain themselves] and #lnk("../../../test/record_test.gleam")[record cases].],
      )
    ]
    #subsection(title: "Tagged union construction")[
      #points(
        [union joins variant and unit_variant continuations with match. A payload variant passes on a tagging function and a unit variant a tagged value; each holds only the variant's identity, never its payload codec, so a nested union's flat size counts each payload once. The identity is unique across runtimes and nodes (an Erlang reference, a JavaScript symbol) and is minted when variant or unit_variant runs, so building a union is not pure and two separately built unions are not equal. A tagged value carries its payload until the union encodes it: the union finds its variant by identity, which proves the payload's type for the one unchecked conversion. Duplicate tags and an empty union are definition errors. #adr(18)],
        [The #term("term-tagged-union") envelope has tag and value for payload variants, and tag alone for unit variants. All other fields reject. A payload variant requires value; a unit variant rejects even an explicitly null value.],
        [Decoding checks repeated and unknown member names before selecting tag. Missing tag, nonstring tag, unknown tag, missing payload, and invalid payload return distinct reasons at tag or value paths. Nested unions retain nested envelopes rather than implicitly flattening variants.],
      )
      #behavior(title: "A unit variant rejects a payload", level: "boundary", area: "Tagged unions")[
        #given[The selected variant declares no payload.]
        #when[The application decodes an object containing value.]
        #then[Decoding returns UnknownField at Field("value").]
      ]
      #behavior(title: "A tagging function belongs to its own union", level: "boundary", area: "Tagged unions")[
        #given[A union's match returns a value tagged by a tagging function or tagged value from another codec.union block, such as one captured from an enclosing union.]
        #when[The application encodes that value through the union.]
        #then[Encoding panics with a message that names the union's tags and says to use only what its own variant and unit_variant pass on.]
        #then[Neither the call to union nor schema finds this mistake, because it is in which value match returns.]
      ]
      #behavior(title: "A payload is encoded after match returns", level: "boundary", area: "Tagged unions")[
        #given[A tagging function is called in match, or anywhere else in the union block.]
        #when[The application encodes a value through the union.]
        #then[The payload's encode callbacks run when the union encodes the value match returned, and only for it; a panic in them happens outside match.]
        #then[A tagged value made once in the union block encodes its payload on every encode, so a mistake in a record in that payload panics there, and schema finds it.]
      ]
      #points(
        [The author owns the union mapping laws: match selects the variant for each native case. Tests exercise N-ary variants and unit shape in #lnk("../../../test/api_control_test.gleam")[public API cases].],
      )
    ]
    #subsection(title: "Format sets")[
      #points(
        [formats joins format continuations with format_of. Each format gives a codec and the constructor of the caller's type that holds what it reads, so the caller's type is a union of its formats and a value names its format. A format passes on a function that holds only the format's identity, as a union variant's tagging function does; Formats is its own builder type, so a variant cannot appear among formats or a format among variants. #adr(23)],
        [A #term("term-format-set") has no envelope: a document is the format's own JSON. Decoding tries the formats in the listed order and keeps the first that reads the document; when none does, the failure is NoMatchingFormat at the set's path with one DecodeError per format, in the listed order, with paths from the value. Encoding writes a value with its own format's codec, so a value read in a format is written back in it and a new value is written in the format of the constructor that built it.],
        [The schema is anyOf of the formats' schemas in the listed order; a set of one format has that format's schema; a format without a schema leaves the set without one. codec.view returns OtherSchema for a format set, so no exhaustive SchemaView match breaks.],
        [No formats is EmptyFormats. Two formats that can match one document are OverlappingFormats with their positions from 0. The check reads the formats' schemas and is exact over the finite profile except that an integer schema and a number range with no integer in it count as overlapping; closed objects are disjoint when one requires a member the other lacks, or a member either requires has disjoint schemas. A format without a schema cannot be compared with the others, which are still compared with each other; the first listed format that reads a document wins. A mistake inside one format is a mistake of the set. The check runs once, when the set is built.],
      )
      #behavior(title: "A value read in a format is written back in it", level: "boundary", area: "Format sets")[
        #given[A format set over a record format without note and one with a required note, whose release builds new values in the format without note.]
        #when[It reads a document with a note and encodes the value it read.]
        #then[It writes the note back; the document is unchanged.]
        #then[A value built in the format without note is written without it, and the codec of that format alone reads it.]
      ]
      #behavior(title: "Overlapping formats are a definition mistake", level: "boundary", area: "Format sets")[
        #given[Two formats of one set can match the same document, such as a record beside the same record with one more optional field.]
        #when[The application builds the set with formats.]
        #then[The call panics with OverlappingFormats and both positions.]
      ]
      #points(
        [The author owns the format mapping: format_of gives each native case its format. Tests cover the rollout, round trips, schema, contract validation, overlap, a format without a schema and foreign tags in #lnk("../../../test/formats_test.gleam")[format set cases].],
      )
    ]
    #subsection(title: "Mappings and custom conversion")[
      #points(
        [map takes total functions in both directions and derives its placeholder from the inner codec. try_map takes fallible functions plus an explicit placeholder; a conversion failure becomes Custom at the current codec path. Both preserve the inner schema without claiming that business checks are schema-expressible.],
        [custom accepts functions over Value, an Option(Schema), and a placeholder. None reports UnknownSchema; Some retains a checked schema but does not independently validate every callback result. Captured state and side effects remain callback-owner responsibility.],
        [placeholder returns description data for composing wrappers. It must never be encoded as fallback application data. A callback invoked during description may encounter this value even when application decoding never accepts it.],
      )
      #behavior(title: "Unknown custom schema propagates", level: "boundary", area: "Custom conversion")[
        #given[A custom child codec supplies no schema.]
        #when[The application requests its enclosing record's schema.]
        #then[The result is UnknownSchema.]
        #then[The package does not infer an accepting document from callbacks.]
      ]
    ]
    #subsection(title: "Paths and safe diagnostics")[
      #points(
        [EncodeError and DecodeError each carry a root-to-leaf List(PathSegment) and structured Reason. Field(name) and Index(index) locate data. Empty paths identify the root; parse failures become InvalidJson at the root with their own byte location.],
        [Built-in rendered value reasons omit input values and unknown names from diagnostics. The typed path can still contain a name from the input. Custom messages render verbatim; the caller owns redaction and user-facing safety.],
        [Reason and ParseReason may gain alternatives without a breaking change. Callers use a fallback branch where exhaustiveness across upgrades matters. Schema errors, document errors, definition errors, parse errors, value errors, and number projections remain separate outcome families.],
      )
    ]
  ])

  #section(title: "Runtime contracts", lead: [This unit loads the finite schema profile, validates immutable values, and checks structural agreement before native decoding.], body: [
    #answers(title: "Runtime contract boundary", responsibility: [Interpret an explicit supported schema and preserve acceptance evidence.], interface: [from_codec, total from_schema, parse, load, schema, same_schema, validate, value, decode, decoder, value_codec.], interactions: [The strict parser owns text limits. The schema model owns checked structure. Native decoding retains the caller's codec.], invariants: [Unsupported constraints never disappear. Matching preserves requiredness, tuple order, bounds, and variant associations.], failure: [LoadError separates JSON admission from document rejection. ValidationError carries first failure path and Reason. Native mismatch is ContractMismatch.])
    #subsection(title: "Schema discovery and public projection")[
      #points(
        [codec.schema returns an opaque #term("term-schema") or UnknownSchema after definition discovery. schema_value renders the schema node; schema_document adds the Draft 2020-12 declaration; schema_json renders the complete document as text.],
        [#term("term-schema-view") has a fixed set of alternatives, each a projection of a finite schema kind.],
        [Descriptions are optional annotations read by codec.description; view looks through them. The latest description at one node replaces the earlier one. Child descriptions remain local to their nodes.],
        [A schema kind added without a breaking change reaches OtherSchema with its rendered schema object. A dedicated projection alternative is a breaking change. PropertySchema and VariantSchema may gain fields; consumers read them by label. No current finite kind produces OtherSchema. #adr(5) records the evolution contract.],
        [map_enum_labels returns the schema with every string-enum label at any depth passed through a caller function. Structure, label order, bounds, property names, union tags and descriptions are unchanged, so the result equals the schema that string_enum of the mapped labels describes in the same places. Two labels of one enumeration mapped to one string return DuplicateEnumLabel with the repeated mapped label; separate enumerations may share a label, and the empty string remains a label. map_descriptions returns the schema with every description passed through a caller function; it is total and the result is a #term("term-contract-match") of its input. Both leave the source codec unchanged, so a codec whose labels were mapped no longer matches a contract of the mapped schema. #adr(17) records the scope.],
      )
    ]
    #subsection(title: "Document loading profile")[
      #points(
        [load requires an object root with exactly the supported Draft 2020-12 URI in `$schema`. It removes that declaration, interprets the remaining supported shape, checks definition invariants, then normalizes. Nested `$schema` declarations reject as NestedDialect.],
      )
      #md-table(3, (
        [Shape], [Accepted members], [Restriction],
        [Any], [Empty object, optionally annotations; nested true], [Root still requires an object and `$schema`; false is not accepted],
        [String / boolean], [type; strings optionally enum], [Enum is nonempty unique string labels],
        [Integer / number], [type; optional minimum and maximum], [Both bounds or neither; inclusive and ordered; integer bounds project to safe native Int],
        [Closed object], [type, properties, required, additionalProperties], [All three structure members explicit; additionalProperties must be false],
        [Homogeneous array], [type, items], [Exactly one item schema],
        [Pair], [type, prefixItems, minItems, maxItems], [Two prefix schemas and both lengths equal two; no items member],
        [Nullable], [anyOf], [Exactly two alternatives, in either order: a plain null schema and one other supported schema of any shape. When the other already accepts null, the null adds nothing and the contract is the other schema],
        [Tagged union], [type object, oneOf], [Nonempty closed variants; tag const string; exactly declared payload presence],
        [Format set], [anyOf], [At least two alternatives, none a plain null schema, no two of which can match one value by the format-set overlap check; an overlap is InvalidDefinition OverlappingFormats at the later alternative],
      ))
      #points(
        [Annotation keywords are accepted on every schema object and never constrain a value: the Draft 2020-12 meta-data vocabulary (title, description, default, examples, deprecated, readOnly, writeOnly) and the core `$comment` and `$id`. description is kept where the codec model holds one; the others are dropped after a check of their meta-schema type, and a wrong type is malformed. format and the content keywords are annotations by default in Draft 2020-12, but they state a constraint the author expects to hold, so they are refused like every other keyword at their member path. The loader does not accept equivalent arbitrary forms, references, open objects, boolean false, standalone null, type arrays, or other anyOf/oneOf: one alternative, a null alternative beside two or more, or alternatives that can match one value. #adr(21) #adr(23)],
        [Duplicate raw document members reject before interpretation. MalformedDocument reports observed keyword type and shape violations. UnsupportedDocument reports unhandled keywords, omitted profile-required members, and restrictions on otherwise valid schema forms. UnsupportedDialect retains the declared dialect; InvalidDefinition locates contradictions in the codec model such as reversed bounds or duplicate enum labels/tags. Each is reported where it is read, so a loaded schema needs no later check. When a document has several mistakes, the first one found is reported; a repeated tag or an overlap is found only after every alternative has been read, so a mistake inside any alternative comes first. #adr(25)],
        [Object profile restrictions return UnsupportedDocument: omitted additionalProperties reports OpenObject; omitted properties or required and undeclared required names report UnsupportedSchemaForm at the member or name path. Schema-valued additionalProperties also rejects as UnsupportedSchemaForm. Explicit wrong member types and duplicate required names remain malformed. No omitted member is filled in to admit a new shape.],
        [Document errors describe the first profile rejection, not complete Draft 2020-12 meta-schema validation. UnsupportedDocument does not certify that the rest of the schema is valid. Boolean roots, missing dialect/type, type arrays, one-sided or nonnative integer bounds, nonstring enum values and tags, and noncanonical tuple/nullable/tagged forms remain refused as unsupported. Actual wrong keyword types remain malformed. Arbitrary third-party protocol schemas are outside the supported profile.],
      )
      #behavior(title: "Profile restrictions do not claim malformed schema", level: "boundary", area: "Document loading")[
        #given[A schema uses an otherwise valid form outside the finite profile.]
        #when[The application requests a runtime contract.]
        #then[Loading refuses it as unsupported at the relevant path.]
        #then[No broader schema form is admitted by changing the diagnostic.]
      ]
      #behavior(title: "Annotation keywords do not block loading", level: "boundary", area: "Document loading")[
        #given[A finite-profile schema carries annotation keywords, as Pydantic, Zod and tool schemas do.]
        #when[The application requests a contract for that schema.]
        #then[Loading succeeds with the same contract as the schema without them.]
        #then[An annotation whose value has the wrong type is malformed at its path.]
      ]
      #behavior(title: "An unsupported keyword remains an error", level: "boundary", area: "Document loading")[
        #given[A finite-profile schema includes an unhandled keyword.]
        #when[The application loads it as a contract.]
        #then[Loading returns UnsupportedDocument at that keyword.]
        #then[No contract with the constraint discarded is returned.]
      ]
      #points(
        [Sources: #lnk("../../../src/json/blueprint/contract.gleam")[loader], #lnk("../../../test/contract_document_test.gleam")[document cases], and #lnk("../../../test/contract_test.gleam")[contract cases].],
      )
    ]
    #subsection(title: "Normalization and schema matching")[
      #points(
        [from_schema is total because every public Schema is checked. from_codec can fail with UnknownSchema and can panic on a source definition mistake. No process-local schema identity token is required.],
        [Normalization recursively sorts object properties by name, enum labels by text, and variants by tag. It retains associations and child order, including the order of a format set's alternatives, which validation tries in turn. Descriptions remain available for rendering; matching separately removes them recursively and also ignores format order, since disjoint formats accept the same documents in any order. Validation of a format set fails with NoMatchingFormat, one failure per alternative. #adr(23)],
        [A contract holds an enum or a union of more than eight alternatives as a set or a dictionary, so validating one value does not scan every alternative. The index replaces the list and is never kept beside it; the normalized schema is rebuilt from it with labels and tags sorted. Smaller enums and unions keep their list.],
        [#term("term-contract-match") is exact equality of those normalized shapes. It is not a solver for equivalence, subtyping, satisfiability, or data migration. A rebuilt equal contract can match a witness.],
      )
      #behavior(title: "Different bounds cannot reuse a witness", level: "boundary", area: "Contract matching")[
        #given[A value was validated under integer bounds zero through ten.]
        #when[The application decodes the witness with a codec declaring zero through eleven.]
        #then[Decoding returns ContractMismatch before native conversion.]
      ]
      #points(
        [Bound equality must hold even when this particular value lies within both ranges. Matching a custom codec's declared schema still does not certify its executable callbacks. #adr(6) records the witness contract.],
      )
    ]
    #subsection(title: "Validation and native conversion")[
      #points(
        [Validation walks the value and returns the first located failure. It checks exact numeric integrality and bounds without native Int/Float projection; it checks exact pair length, list elements, enum labels, closed property requiredness, and tagged payload shape.],
        [Closed object and union validation reject duplicate or unknown names before validating declared children. Required properties and payloads retain Field paths; collections retain Index paths. AnySchema accepts the supplied value unchanged, including a manually constructed raw Object with duplicate members.],
        [Successful validation creates the opaque witness. contract.decode obtains the retained codec's schema, compares normalized shapes, then invokes that codec's native decoder. Schema mismatch and unavailable schema both become ContractMismatch. contract.decoder makes that comparison once for a codec and a contract and returns a function for many witnesses; the function still refuses a witness whose accepting schema has another normalized shape.],
        [A witness for the mathematical integer 1e30 fails codec.int native decoding on JavaScript, where it is not a safe integer, and one of more than 800 digits fails it on both targets. A witness for a finite exact number beyond binary64 can fail codec.float with FloatOutOfRange. Those outcomes do not invalidate the mathematical schema.],
        [contract.value_codec supplies Codec(ValidatedValue) with the contract's schema. Decoding validates against that finite schema and returns the witness; a failure retains the validation path and Reason in DecodeError, and enclosing record and collection codecs prepend their Field and Index paths. Encoding writes the witness's Value unchanged, retaining object order and exact numbers. The codec's placeholder is a witness of a small value the contract accepts, so every witness passed its contract.],
        [Encoding trusts a witness of this contract, or of one whose normalized shape is equal, without validating again. A witness of another schema is validated again, and a refusal is an EncodeError with the first validation path and Reason. Typed and generated codecs do not gain a separate schema-validation pass. Schema acceptance does not certify caller callbacks or business policy. #adr(6) records the scope and migration cost; #adr(24) moves the check from encoding to the witness.],
        [Direct validate/load have no independent depth, width, or time guard. Parsed text has a byte-admission bound, which is not a heap quota; manually assembled values carry no admission proof. Consumers choose bounded construction/admission where their threat model requires it.],
        [Object validation searches names with string-specific comparisons up to 40 input members and builds a temporary dictionary above that count. A direct check of the first 32 members rejects an early name failure before the dictionary is built. Accepted values, member order, and first-error paths do not depend on the cutoff, and the dictionary is discarded after each validation. #adr(9) records the trade-off.],
      )
      #behavior(title: "The dynamic codec encodes only validated values", level: "boundary", area: "Value encoding")[
        #given[The application retains a contract-backed value codec.]
        #when[The application encodes a ValidatedValue of that contract through it.]
        #then[The witness's Value is written unchanged.]
        #then[A Value the contract refuses has no witness, so the refusal is the ValidationError from validate, with the first path and reason, before anything is encoded.]
        #then[A witness of another schema that this contract refuses returns an encoding failure with the first validation path and reason.]
      ]
    ]
  ])

  #section(title: "Unsupported schema families", lead: [The finite profile is the whole supported schema language. A document outside it is refused and never partially interpreted.], body: [
    #md-table(3, (
      [Family], [Status], [Contract required before support],
      [String constraints], [Refused], [Length, patterns, and explicit format semantics: Unicode length policy, regex dialect and limits, annotation versus assertion],
      [Numeric constraints], [Only inclusive bounds are supported], [Exclusivity and multipleOf: exact arithmetic, projection distinction, hostile-resource budgets],
      [Collections and objects], [Closed objects, homogeneous lists and pairs only], [Additional item and property constraints and broader object models: uniqueness, contains, pattern properties, limits and error selection],
      [Enums and alternatives], [String enums, nullable values, tagged unions and disjoint format sets only], [Numeric enums, aliases, and overlapping alternatives: canonical encoding, overlap, branch failures, equivalence limits],
      [References and recursion], [Refused by the runtime profile], [Recursive codec and schema families and named definitions: resolution scope, cycles, finite traversal and expansion, recursive laws],
      [Raw unmodeled schemas], [Refused], [Data for consumer policy without a validation claim: supported interpretation and admission stay explicit],
      [Evolution], [No fixtures], [Schema and wire migration fixtures: compatibility direction and accepted transformations],
    ))
    #points(
      [A family enters the profile only when it defines encoding and decoding agreement, schema semantics, rejection behavior, finite resource policy, and independent oracle fixtures. No constraint is silently discarded to accept a remote schema.],
      [Provider and protocol consumers own admission of a supported schema. They may reject AnySchema, tuple forms, optionality, unions, numeric precision, or future OtherSchema independently of generic local validity. Successful local loading is not proof of remote acceptance.],
      [#adr(1) records the rationale and scope. The legacy schema renderer that described a broader language without enforcing it is removed (#adr(20)).],
    )
  ])

  #section(title: "Verification and host boundaries", lead: [Verification distinguishes finite acceptance and native projection.], body: [
    #subsection(title: "Oracle and behavioral evidence")[
      #points(
        [The independent oracle compares emitted and normalized schemas, codec decoding, and runtime validation with Python jsonschema Draft202012Validator against a frozen manifest. Selected cases carry stable identifiers and expected schemas/instances; missing, extra, duplicate, or replaced cases fail closed.],
        [The frozen manifest holds the finite cases in named families. Duplicate-key evidence is checked before native export can erase it. Exact-number kernel tests and target float-bit tests remain separate from this Boolean finite corpus. The retained 62-case Erlang arithmetic oracle executes the public number API and independently recomputes its results with Python Decimal and Fraction; both-target unit tests retain native-integer differences.],
        [Constructor law tests cover admitted native encode/decode and valid re-encoding where applicable. The contract-backed value adapter enforces finite schema acceptance when decoding and encodes only witnesses, validating a witness of another schema again. Custom mapping and native projection constraints require their own explicit law scope.],
        [Hostile tests exercise parser grammar, resource bounds, duplicate keys, malformed/unsupported schemas, and deterministic generated inputs. Wide collection traversal uses tail-recursive paths where the implementation supplies them; caller-constructed unbounded trees retain no guaranteed stack bound.],
        [The pinned JSONTestSuite byte corpus runs on both targets without network access. Two upstream-valid duplicate-name documents are explicit strict-policy refusals; each implementation-defined fixture has a declared result. Deterministic generated documents and mutations compare acceptance and exact rendered meaning with Python JSON decoding and symbolic normalized decimal coefficients and exponents. Successful byte admission also agrees with text admission and parse/render/parse. This bounded corpus is not exhaustive fuzzing or general conformance certification.],
        [Sources: #lnk("../../../test/schema_check.py")[independent checker], #lnk("../../../test/schema_manifest.json")[frozen manifest], #lnk("../../../test/schema_oracle_test.gleam")[runtime cases], and #lnk("../../../test/hostile_test.gleam")[hostile cases]. #lnk("../../ORACLE.md")[The oracle document] pins the references, states reproducible commands and evidence limits; #adr(2) records the source attribution.],
      )
    ]
    #subsection(title: "Native host boundaries")[
      #points(
        [Erlang/OTP and Node targets exercise the common public contracts with explicit safe-integer, object-order, parse-location and runtime-capacity differences. Number FFI owns host byte handling, integer admission, binary64 parts, exact decimal/binary comparison, and exact decimal expansion. JSON FFI owns bounded byte checks, JavaScript host-string scalar validation and copied strings; internal dynamic FFI preserves legacy/native decoder conversion.],
        [FFI cannot trust an external host caller's Gleam type annotation. JavaScript adversarial tests inject nonfinite, fractional, unsafe, and previously rounded Int values. Native function name/arity changes need explicit upgrade audits because foreign callers bypass Gleam compiler checks.],
        [Sources: #lnk("../../../src/json_number_ffi.erl")[Erlang number FFI], #lnk("../../../src/json_number_ffi.mjs")[JavaScript number FFI], #lnk("../../../src/json_blueprint_ffi.erl")[Erlang JSON FFI], and #lnk("../../../src/json_blueprint_ffi.mjs")[JavaScript JSON FFI].],
      )
    ]
  ])


  #section(title: "End-to-end walkthrough", lead: [A caller retains one User codec, admits text, publishes its schema, and can validate runtime data before native conversion.], body: [
    #points(
      [User has name:String, age:Int bounded zero through 150, optional email:String, and Role encoded as admin/member. The record builder ends in User(name:, age:, email:, role:) and supplies native getters for each field.],
      [The input {"name":"Ada","age":36,"role":"admin"} passes byte admission, retains exact age, and decodes email as None. Encoding omits email. Schema publication includes closed properties, required name/age/role, exact age bounds, and the enum labels.],
    )
    #sequence(title: "Validation precedes native conversion", caption: [The sequence is synchronous. Callback behavior belongs to the retained native codec; no process or transport is implied.], participants: (
      (id: "app", label: "Application", shape: "actor"),
      (id: "parser", label: "Value parser"),
      (id: "contract", label: "Contract"),
      (id: "codec", label: "User codec"),
    ), steps: (
      seq-msg("app", "parser", "parse text within configured limits"),
      seq-msg("parser", "app", "immutable Value", dashed: true),
      seq-msg("app", "contract", "validate retained schema and Value"),
      seq-msg("contract", "app", "ValidatedValue or located rejection", dashed: true),
      seq-msg("app", "contract", "decode retained witness with User codec"),
      seq-msg("contract", "codec", "after normalized structural match"),
      seq-msg("codec", "contract", "native conversion result", dashed: true),
      seq-msg("contract", "app", "User or native decoding failure", dashed: true),
    ))
    #points(
      [An age of 151 fails at Field("age") with IntegerOutsideRange. An explicit email:null fails unless that field's inner codec is nullable. A repeated age key fails text admission before conversion.],
      [A remote schema can be parsed only if it belongs to the finite profile. A default-open object is refused as an unsupported form. A consumer needing broader remote schemas must preserve the unsupported result rather than substitute a permissive contract.],
      [Mapping User into an application-specific type retains the wire schema. The application handles Custom failures explicitly and owns mapping laws. Admitting a tool or provider request remains that consumer's separate decision.],
    )
  ])
  #pagebreak(weak: true)
]
