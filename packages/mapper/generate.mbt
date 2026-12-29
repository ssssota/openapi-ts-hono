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
fn schema(doc : Json, value : Json) -> String raise {
  if value == false {
    return "never"
  }
  let parts = []
  if field(value, "$ref") is String(pointer) {
    let key = reference(doc, pointer, "schemas").0
    parts.push("schemas[" + quote(key) + "]")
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
      "object" | "" => {
        let props = []
        let required = items(field(value, "required"))
        for name, v in fields(field(value, "properties")) {
          props.push(
            property(
              name,
              schema(doc, v),
              optional=!required.contains(Json::string(name)),
            ),
          )
        }
        let extra = field(value, "additionalProperties")
        if extra == true || extra is Object(_) {
          props.push("[key: string]: " + schema(doc, extra))
        }
        if !props.is_empty() {
          types.push(record(props))
        } else if k == "object" {
          types.push(
            if extra == false {
              "Record<string, never>"
            } else {
              "Record<string, unknown>"
            },
          )
        }
      }
      other => fail("Unsupported schema type " + other)
    }
  }
  if !types.is_empty() {
    parts.push("(" + types.join(" | ") + ")")
  }
  let ty = if parts.is_empty() { "unknown" } else { parts.join(" & ") }
  if field(value, "nullable") == true {
    "(" + ty + " | null)"
  } else {
    ty
  }
}

///|
fn content(doc : Json, value : Json) -> String raise {
  let media = []
  for mime, entry in fields(field(value, "content")) {
    media.push(property(mime, schema(doc, field(entry, "schema"))))
  }
  if media.is_empty() {
    "Record<string, never>"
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
      groups[loc][name] = property(
        name,
        schema(doc, field(p, "schema")),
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
