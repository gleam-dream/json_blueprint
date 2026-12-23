// Run in a separate Node process: it replaces JSON.parse after Blueprint is
// imported. A runtime that has source text can still withhold it for one number,
// as Node 24 before 24.22.1 did for a member whose key it had read wrongly.
import assert from "node:assert/strict";

const v =
  await import("../build/dev/javascript/json_blueprint/json/blueprint/value.mjs");
const c =
  await import("../build/dev/javascript/json_blueprint/json/blueprint/codec.mjs");
const limits = v.default_limits();
assert.ok(v.parse('{"a":1,"b":2}', limits).isOk());

const parse = JSON.parse;
JSON.parse = (source, revive) =>
  parse(source, function (key, value, context) {
    return revive.call(this, key, value, key === "b" ? {} : context);
  });
assert.ok(v.parse('{"a":1}', limits).isOk());
for (const number of ["2", "2.5", "1e400"]) {
  const result = v.parse(`{"a":1,"b":${number}}`, limits);
  assert.equal(result.isOk(), false);
  assert.ok(result[0].reason instanceof v.UnsupportedRuntime);
}
const decoded = c.decode_json(c.list(c.value()), '[{"b":2}]');
assert.equal(decoded.isOk(), false);
assert.ok(decoded[0].reason[0].reason instanceof v.UnsupportedRuntime);
console.log("Lost numeric source text: explicit refusal passed");
