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
      "Array<schemas[\"Tree\"]>", "\"q\": (boolean)", "\"tag\"?: (string)", "\"requestBody\":",
      "\"text/plain\"", "204:",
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
