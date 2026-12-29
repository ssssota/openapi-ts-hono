///|
test "recursive schemas, merged parameters and multiple media" {
  let doc = @json.parse(
    (
      #|{"openapi":"3.1.0","components":{"schemas":{"Tree":{"type":"object","properties":{"children":{"type":"array","items":{"$ref":"#/components/schemas/Tree"}}}}}},
      #|"paths":{"/":{"parameters":[{"name":"q","in":"query","schema":{"type":"integer"}},{"name":"tag","in":"query","schema":{"type":"string"}}],
      #|"post":{"parameters":[{"name":"q","in":"query","required":true,"schema":{"type":"boolean"}}],
      #|"requestBody":{"required":true,"content":{"application/json":{"schema":{"$ref":"#/components/schemas/Tree"}}}},
      #|"responses":{"201":{"content":{"text/plain":{"schema":{"type":"string"}},"application/json":{"schema":{"type":"integer"}}}},"204":{"description":"Empty"}}}}}}
    ),
  )
  let result = generate(doc)
  for
    part in [
      "Array<Schema0>", "\"Tree\": Schema0", "\"q\": (boolean)", "\"tag\"?: (string)",
      "\"requestBody\":", "\"text/plain\"", "204:",
    ] {
    assert_true(result.contains(part))
  }
  assert_false(result.contains("\"q\"?:"))
}

///|
test "rpc lifecycle and errors" {
  inspect(respond("{\"method\":\"cancel\"}"), content="")
  let closed = @json.parse(respond("{\"method\":\"closeProject\",\"id\":42}"))
  assert_eq(field(closed, "id"), Json::number(42))
  assert_true(field(closed, "result") is Null)
  let result = transform_result(
    (
      #|openapi: 3.0.0
      #|components:
      #|  schemas:
      #|    A: { $ref: '#/components/schemas/B' }
    ),
  )
  assert_true(result.stringify().contains("Missing reference"))
}

///|
test "candidate merging and membership scans respect the work budget" {
  let doc : Json = { "openapi": "3.1.0" }
  let choices : Json = { "enum": [1, 2, 3, 4, 5, 6] }
  let union : Json = { "anyOf": [choices] }
  assert_true(candidates(doc, union, 0, Ref(5)) is None)
  assert_true(matches_literal(doc, choices, 6, 0, Ref(3)) is None)
  assert_true(matches_literal(doc, choices, 6, 0, Ref(20)) == Some(true))
}

///|
test "large enum falls back without losing the last candidate" {
  let doc : Json = { "openapi": "3.1.0" }
  let values = Array::makei(20000, i => Json::number(i.to_double()))
  let union : Json = { "anyOf": [{ "enum": values }] }
  assert_true(candidates(doc, union, 0, Ref(16384)) is None)
  let result = schema({ doc, aliases: Map([]), expanding: Map([]), }, union)
  assert_true(result.contains("0 | 1 | 2"))
  assert_true(result.contains("19998 | 19999"))
}
