///|
fn fields(value : Json) -> Map[String, Json] {
  match value {
    Object(m) => m
    _ => {}
  }
}

///|
fn items(value : Json) -> Array[Json] {
  match value {
    Array(a) => a
    _ => []
  }
}

///|
fn field(value : Json, key : String) -> Json {
  fields(value).get(key).unwrap_or(Json::null())
}

///|
fn str(value : Json) -> String {
  match value {
    String(s) => s
    _ => ""
  }
}

///|
fn quote(s : String) -> String {
  Json::string(s).stringify(escape_slash=false)
}

///|
fn record(parts : Array[String]) -> String {
  "{ " + parts.join("; ") + " }"
}

///|
fn property(name : String, ty : String, optional~ : Bool = false) -> String {
  quote(name) + (if optional { "?: " } else { ": " }) + ty
}

///|
fn reference(
  doc : Json,
  pointer : String,
  section : String,
) -> (String, Json) raise {
  let prefix = "#/components/" + section + "/"
  guard pointer.has_prefix(prefix) else {
    fail("Unsupported reference " + pointer)
  }
  let key = pointer[prefix.length():]
    .to_owned()
    .replace_all(old="~1", new="/")
    .replace_all(old="~0", new="~")
  guard fields(field(field(doc, "components"), section)).get(key) is Some(value) else {
    fail("Missing reference " + pointer)
  }
  (key, value)
}

///|
fn resolve(doc : Json, value : Json, section : String) -> Json raise {
  let mut result = value
  let seen : Map[String, Bool] = Map([])
  while field(result, "$ref") is String(pointer) {
    if seen.contains(pointer) {
      fail("Circular reference " + pointer)
    }
    seen[pointer] = true
    result = reference(doc, pointer, section).1
  }
  result
}

///|
fn object_type(doc : Json, value : Json) -> String raise {
  let props = []
  let known = fields(field(value, "properties"))
  let required = items(field(value, "required"))
  let extra = field(value, "additionalProperties")
  let index_types = []
  for name, v in known {
    let ty = schema(doc, v)
    let optional = !required.contains(Json::string(name))
    props.push(property(name, ty, optional~))
    // A TS index signature also applies to the named keys.
    if extra is Object(_) {
      index_types.push(ty)
      if optional {
        index_types.push("undefined")
      }
    }
  }
  for key in required {
    if key is String(name) && !known.contains(name) {
      if extra == false {
        return "never"
      }
      props.push(property(name, schema(doc, extra)))
    }
  }
  if extra is Object(_) {
    index_types.push(schema(doc, extra))
    props.push("[key: string]: " + index_types.join(" | "))
  } else if extra != false {
    props.push("[key: string]: unknown")
  }
  if !props.is_empty() {
    record(props)
  } else if extra == false {
    "Record<string, never>"
  } else {
    "Record<string, unknown>"
  }
}

///|
// When every branch is a literal set we can count matches exactly. Fall
// back to a structural union if any other constraint can affect membership.
fn exclusive_literals(branches : Array[Json]) -> String? {
  let counts : Map[String, Int32] = Map([])
  for branch in branches {
    let constraints = fields(branch)
    if constraints.length() != 1 {
      return None
    }
    let values = match branch {
      { "const": v, .. } => [v]
      { "enum": Array(vs), .. } => vs
      _ => return None
    }
    let seen : Map[String, Bool] = Map([])
    for v in values {
      if v is Object(_) || v is Array(_) {
        return None
      }
      let literal = v.stringify()
      if !seen.contains(literal) {
        counts[literal] = counts.get(literal).unwrap_or(0) + 1
        seen[literal] = true
      }
    }
  }
  let result = []
  for literal, count in counts {
    if count == 1 {
      result.push(literal)
    }
  }
  Some(if result.is_empty() { "never" } else { "(" + result.join(" | ") + ")" })
}

///|
fn schema(doc : Json, value : Json) -> String raise {
  if value == false {
    return "never"
  }
  let legacy = str(field(doc, "openapi")).has_prefix("3.0.")
  let parts = []
  if field(value, "$ref") is String(pointer) {
    let key = reference(doc, pointer, "schemas").0
    parts.push("schemas[" + quote(key) + "]")
    if legacy {
      return parts[0]
    }
  }
  if fields(value).get("const") is Some(c) {
    parts.push(c.stringify())
  }
  if field(value, "enum") is Array(values) {
    if values.is_empty() {
      return "never"
    }
    parts.push("(" + values.map(v => v.stringify()).join(" | ") + ")")
  }
  for op in ["oneOf", "anyOf", "allOf"] {
    let members = items(field(value, op))
    if !members.is_empty() {
      if op == "oneOf" && exclusive_literals(members) is Some(literals) {
        parts.push(literals)
        continue
      }
      let joiner = if op == "allOf" { " & " } else { " | " }
      parts.push("(" + members.map(v => schema(doc, v)).join(joiner) + ")")
    }
  }
  let kind = field(value, "type")
  let kinds = if kind is Array(a) { a } else { [kind] }
  let types = []
  for k in kinds {
    match str(k) {
      "integer" | "number" => types.push("number")
      "string" | "boolean" | "null" => types.push(str(k))
      "array" => types.push("Array<" + schema(doc, field(value, "items")) + ">")
      "object" => types.push(object_type(doc, value))
      "" => {
        // Without an explicit type, object and array keywords apply only
        // to instances of their respective kinds.
        let keys = fields(value)
        if keys.contains("properties") ||
          keys.contains("required") ||
          keys.contains("additionalProperties") ||
          keys.contains("items") {
          types.push("string | number | boolean | null")
          types.push(object_type(doc, value))
          types.push("Array<" + schema(doc, field(value, "items")) + ">")
        }
      }
      other => fail("Unsupported schema type " + other)
    }
  }
  // OAS 3.0 widens type only. Other constraints still apply to null.
  if legacy && kind is String(_) && field(value, "nullable") == true {
    types.push("null")
  }
  if !types.is_empty() {
    parts.push("(" + types.join(" | ") + ")")
  }
  if parts.is_empty() {
    "unknown"
  } else {
    parts.join(" & ")
  }
}

///|
fn content(doc : Json, value : Json) -> String raise {
  let media = []
  for mime, entry in fields(field(value, "content")) {
    media.push(property(mime, schema(doc, field(entry, "schema"))))
  }
  if media.is_empty() {
    "{ content?: never }"
  } else {
    record(["content: " + record(media)])
  }
}

///|
fn operation(doc : Json, path : Json, op : Json) -> String raise {
  let parts = []
  let groups : Map[String, Map[String, String]] = Map([])
  for source in [path, op] {
    for entry in items(field(source, "parameters")) {
      let p = resolve(doc, entry, "parameters")
      let loc = str(field(p, "in"))
      let name = str(field(p, "name"))
      if !groups.contains(loc) {
        groups[loc] = Map([])
      }
      let parameter_schema = match fields(p).get("content") {
        Some(Object(media)) => {
          guard media.values().to_array() is [entry] else {
            fail("Expected exactly one media type for parameter " + name)
          }
          field(entry, "schema")
        }
        _ => field(p, "schema")
      }
      groups[loc][name] = property(
        name,
        schema(doc, parameter_schema),
        optional=loc != "path" && field(p, "required") != true,
      )
    }
  }
  let params = []
  for loc, group in groups {
    params.push(property(loc, record(group.values().to_array())))
  }
  if !params.is_empty() {
    parts.push("parameters: " + record(params))
  }
  if fields(op).get("requestBody") is Some(entry) {
    let body = resolve(doc, entry, "requestBodies")
    parts.push(
      property(
        "requestBody",
        content(doc, body),
        optional=field(body, "required") != true,
      ),
    )
  }
  let responses = []
  for status, entry in fields(field(op, "responses")) {
    if !status.has_prefix("x-") {
      let key = if status.length() == 3 &&
        status.iter().all(c => c >= '0' && c <= '9') {
        status
      } else {
        quote(status)
      }
      responses.push(
        key + ": " + content(doc, resolve(doc, entry, "responses")),
      )
    }
  }
  parts.push("responses: " + record(responses))
  record(parts)
}

///|
fn generate(doc : Json) -> String raise {
  guard str(field(doc, "openapi")).has_prefix("3.") else {
    fail("Expected an OpenAPI 3 document")
  }
  let schemas = []
  for name, v in fields(field(field(doc, "components"), "schemas")) {
    schemas.push(property(name, schema(doc, v)))
  }
  let paths = []
  let operations = []
  for path, entry in fields(field(doc, "paths")) {
    if !path.has_prefix("/") {
      continue
    }
    let item = resolve(doc, entry, "pathItems")
    let methods = []
    for
      verb in [
        "get", "put", "post", "delete", "options", "head", "patch", "trace", "query",
      ] {
      if fields(item).get(verb) is Some(op) {
        methods.push(property(verb, operation(doc, item, op)))
        if field(op, "operationId") is String(id) {
          operations.push(
            property(id, "paths[" + quote(path) + "][" + quote(verb) + "]"),
          )
        }
      }
    }
    paths.push(property(path, record(methods)))
  }
  "export interface schemas " +
  record(schemas) +
  "\nexport interface paths " +
  record(paths) +
  "\nexport interface operations " +
  record(operations) +
  "\n"
}
