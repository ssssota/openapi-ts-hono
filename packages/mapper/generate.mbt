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
priv struct Projection {
  doc : Json
  aliases : Map[String, String]
  expanding : Map[String, Bool]
}

///|
fn object_type(ctx : Projection, value : Json) -> String raise {
  let props = []
  let known = fields(field(value, "properties"))
  let required : Map[String, Bool] = Map([])
  for key in items(field(value, "required")) {
    if key is String(name) {
      required[name] = true
    }
  }
  let extra = field(value, "additionalProperties")
  let index_types = []
  for name, v in known {
    let ty = schema(ctx, v)
    let optional = !required.contains(name)
    props.push(property(name, ty, optional~))
    // A TS index signature also applies to the named keys.
    if extra is Object(_) {
      index_types.push(ty)
      if optional {
        index_types.push("undefined")
      }
    }
  }
  for name, _ in required {
    if !known.contains(name) {
      if extra == false {
        return "never"
      }
      props.push(property(name, schema(ctx, extra)))
    }
  }
  if extra is Object(_) {
    index_types.push(schema(ctx, extra))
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
fn schema(ctx : Projection, value : Json) -> String raise {
  let doc = ctx.doc
  if value == false {
    return "never"
  }
  let legacy = str(field(doc, "openapi")).has_prefix("3.0.")
  let value = effective_schema(doc, value)
  if ["allOf", "oneOf", "anyOf"].any(key => fields(value).contains(key)) {
    if literal_projection(doc, value) is Some(ty) {
      return ty
    }
    if fields(value).contains("allOf") &&
      intersect_objects(ctx, value) is Some(ty) {
      return ty
    }
  }
  let parts = []
  if field(value, "$ref") is String(pointer) {
    let key = reference(doc, pointer, "schemas").0
    parts.push(ctx.aliases[key])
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
      parts.push("(" + members.map(v => schema(ctx, v)).join(joiner) + ")")
    }
  }
  let kind = field(value, "type")
  let kinds = if kind is Array(a) { a } else { [kind] }
  let types = []
  for k in kinds {
    match str(k) {
      "integer" | "number" => types.push("number")
      "string" | "boolean" | "null" => types.push(str(k))
      "array" => types.push("Array<" + schema(ctx, field(value, "items")) + ">")
      "object" => types.push(object_type(ctx, value))
      "" => {
        // Without an explicit type, object and array keywords apply only
        // to instances of their respective kinds.
        let keys = fields(value)
        if keys.contains("properties") ||
          keys.contains("required") ||
          keys.contains("additionalProperties") ||
          keys.contains("items") {
          types.push("string | number | boolean | null")
          types.push(object_type(ctx, value))
          types.push("Array<" + schema(ctx, field(value, "items")) + ">")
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
fn content(ctx : Projection, value : Json) -> String raise {
  let media = []
  for mime, entry in fields(field(value, "content")) {
    media.push(property(mime, schema(ctx, field(entry, "schema"))))
  }
  if media.is_empty() {
    "{ content?: never }"
  } else {
    record(["content: " + record(media)])
  }
}

///|
fn operation(ctx : Projection, path : Json, op : Json) -> String raise {
  let doc = ctx.doc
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
        schema(ctx, parameter_schema),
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
        content(ctx, body),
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
        key + ": " + content(ctx, resolve(doc, entry, "responses")),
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
  let definitions = fields(field(field(doc, "components"), "schemas"))
  // TypeScript permits recursion through Array<T> when T is a type alias.
  // An indexed access on the interface being defined would trigger TS2502.
  let aliases : Map[String, String] = Map([])
  for name, _ in definitions {
    aliases[name] = "Schema" + aliases.length().to_string()
  }
  let ctx : Projection = { doc, aliases, expanding: Map([]), }
  let declarations = []
  for name, v in definitions {
    let type_name = aliases[name]
    declarations.push("type " + type_name + " = " + schema(ctx, v) + ";\n")
    schemas.push(property(name, type_name))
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
        methods.push(property(verb, operation(ctx, item, op)))
        if field(op, "operationId") is String(id) {
          operations.push(
            property(id, "paths[" + quote(path) + "][" + quote(verb) + "]"),
          )
        }
      }
    }
    paths.push(property(path, record(methods)))
  }
  declarations.join("") +
  "export interface schemas " +
  record(schemas) +
  "\nexport interface paths " +
  record(paths) +
  "\nexport interface operations " +
  record(operations) +
  "\n"
}
