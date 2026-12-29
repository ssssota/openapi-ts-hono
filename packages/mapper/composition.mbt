// OpenAPI 3.0 Reference Objects ignore siblings. Normalize before any
// shortcut can inspect a sibling type, enum, or object constraint.

///|
fn effective_schema(doc : Json, value : Json) -> Json {
  if field(value, "$ref") is String(pointer) &&
    str(field(doc, "openapi")).has_prefix("3.0.") {
    return { "$ref": pointer }
  }
  value
}

// Charge every potential comparison before starting a linear scan.
// None signals that the caller must fall back without using a partial set.

///|
fn bounded_contains(
  values : Array[Json],
  v : Json,
  budget : Ref[Int32],
) -> Bool? {
  if values.length() >= budget.val {
    return None
  }
  budget.val -= values.length() + 1
  Some(values.contains(v))
}

// A finite domain bounds the candidate values even when other conjuncts
// are not finite. A union needs a bound for every branch.

///|
fn candidates(
  doc : Json,
  s : Json,
  depth : Int32,
  budget : Ref[Int32],
) -> Array[Json]? raise {
  budget.val -= 1
  if depth > 32 || budget.val < 0 {
    return None
  }
  if s == false {
    return Some([])
  }
  let s = effective_schema(doc, s)
  if fields(s).get("const") is Some(v) {
    return Some([v])
  }
  if field(s, "enum") is Array(vs) {
    return Some(vs)
  }
  if field(s, "$ref") is String(p) {
    if candidates(doc, reference(doc, p, "schemas").1, depth + 1, budget)
      is Some(vs) {
      return Some(vs)
    }
  }
  for part in items(field(s, "allOf")) {
    if candidates(doc, part, depth + 1, budget) is Some(vs) {
      return Some(vs)
    }
  }
  for op in ["anyOf", "oneOf"] {
    if field(s, op) is Array(branches) {
      let values = []
      for part in branches {
        guard candidates(doc, part, depth + 1, budget) is Some(vs) else {
          return None
        }
        for v in vs {
          guard bounded_contains(values, v, budget) is Some(found) else {
            return None
          }
          if !found {
            values.push(v)
          }
        }
      }
      return Some(values)
    }
  }
  None
}

// None means a constraint is outside the exact subset. In that case keep
// the ordinary structural projection rather than guessing a match count.

///|
fn matches_literal(
  doc : Json,
  s : Json,
  v : Json,
  depth : Int32,
  budget : Ref[Int32],
) -> Bool? raise {
  budget.val -= 1
  if depth > 32 || budget.val < 0 {
    return None
  }
  if s == false {
    return Some(false)
  }
  let legacy = str(field(doc, "openapi")).has_prefix("3.0.")
  let s = effective_schema(doc, s)
  for key, constraint in fields(s) {
    match key {
      "title"
      | "description"
      | "default"
      | "examples"
      | "example"
      | "nullable" => ()
      "const" => if constraint != v { return Some(false) }
      "enum" => {
        let found = bounded_contains(items(constraint), v, budget)
        if found != Some(true) {
          return found
        }
      }
      "type" => {
        if legacy && v is Null && field(s, "nullable") == true {
          continue
        }
        let types = if constraint is Array(a) { a } else { [constraint] }
        let kind : Json = match v {
          Null => "null"
          String(_) => "string"
          Number(_, ..) => "number"
          True | False => "boolean"
          Array(_) => "array"
          Object(_) => "object"
        }
        guard bounded_contains(types, kind, budget) is Some(found) else {
          return None
        }
        if !found {
          if v is Number(n, ..) && types.contains("integer") && n.floor() == n {
            continue
          }
          return Some(false)
        }
      }
      "$ref" => {
        let target = reference(doc, str(constraint), "schemas").1
        let matched = matches_literal(doc, target, v, depth + 1, budget)
        if matched != Some(true) {
          return matched
        }
      }
      "required" =>
        if v is Object(m) {
          for name in items(constraint) {
            budget.val -= 1
            if budget.val < 0 {
              return None
            }
            if !m.contains(str(name)) {
              return Some(false)
            }
          }
        }
      "properties" | "additionalProperties" =>
        if v is Object(m) {
          let known = fields(field(s, "properties"))
          for name, child in m {
            budget.val -= 1
            if budget.val < 0 {
              return None
            }
            if known.contains(name) != (key == "properties") {
              continue
            }
            let rule = if known.contains(name) {
              known[name]
            } else {
              constraint
            }
            let result = matches_literal(doc, rule, child, depth + 1, budget)
            if result != Some(true) {
              return result
            }
          }
        }
      "items" =>
        if v is Array(vs) {
          for child in vs {
            let result = matches_literal(
              doc,
              constraint,
              child,
              depth + 1,
              budget,
            )
            if result != Some(true) {
              return result
            }
          }
        }
      "allOf" | "anyOf" | "oneOf" => {
        let branches = items(constraint)
        let mut count = 0
        for part in branches {
          guard matches_literal(doc, part, v, depth + 1, budget) is Some(ok) else {
            return None
          }
          if ok {
            count += 1
          }
        }
        if (key == "allOf" && count != branches.length()) ||
          (key == "anyOf" && count == 0) ||
          (key == "oneOf" && count != 1) {
          return Some(false)
        }
      }
      _ => return None
    }
  }
  Some(true)
}

///|
fn literal_projection(doc : Json, value : Json) -> String? raise {
  // Bound expansion of repeated references. Exhaustion falls back to normal
  // schema generation without changing the source document.
  let budget = Ref(16384)
  guard candidates(doc, value, 0, budget) is Some(values) else { return None }
  let literals = []
  for v in values {
    guard matches_literal(doc, value, v, 0, budget) is Some(ok) else {
      return None
    }
    if ok {
      literals.push(v.stringify())
    }
  }
  Some(
    if literals.is_empty() {
      "never"
    } else {
      "(" + literals.join(" | ") + ")"
    },
  )
}

// Preserve each allOf branch's local property names. A required key must
// be accepted by every branch, including those that do not declare it.

///|
fn collect_objects(
  doc : Json,
  value : Json,
  parts : Array[Json],
  depth : Int32,
) -> Bool raise {
  if depth > 32 || parts.length() > 1024 || !(value is Object(_)) {
    return false
  }
  let value = effective_schema(doc, value)
  for key, _ in fields(value) {
    match key {
      "type" => if field(value, "type") != "object" { return false }
      "properties"
      | "additionalProperties"
      | "required"
      | "allOf"
      | "$ref"
      | "title"
      | "description" => ()
      _ => return false
    }
  }
  if field(value, "$ref") is String(p) {
    if !collect_objects(doc, reference(doc, p, "schemas").1, parts, depth + 1) {
      return false
    }
  }
  for part in items(field(value, "allOf")) {
    if !collect_objects(doc, part, parts, depth + 1) {
      return false
    }
  }
  parts.push(value)
  true
}

///|
fn intersect_objects(ctx : Projection, value : Json) -> String? raise {
  let parts = []
  if !collect_objects(ctx.doc, value, parts, 0) {
    return None
  }
  // A property can lead back to an enclosing allOf through a reference.
  // Keep that reference as an alias instead of expanding the object again.
  let expanding = ctx.expanding.copy()
  let extras = []
  let keys : Map[String, Bool] = Map([])
  let mut explicit = false
  let mut closed = false
  for part in parts {
    if field(part, "$ref") is String(pointer) {
      if ctx.expanding.contains(pointer) {
        return None
      }
      expanding[pointer] = true
    }
    let extra = field(part, "additionalProperties")
    if extra is Object(_) {
      extras.push(extra)
    }
    if field(part, "type") == "object" {
      explicit = true
    }
    if extra == false {
      closed = true
    }
    for name, _ in fields(field(part, "properties")) {
      if !keys.contains(name) {
        keys[name] = false
      }
    }
    for key in items(field(part, "required")) {
      keys[str(key)] = true
    }
  }
  let ctx : Projection = { ..ctx, expanding, }
  if !explicit && !closed && keys.is_empty() {
    return None
  }
  let props = []
  let index_types = []
  let other = "string | number | boolean | null | unknown[]"
  for name, required in keys {
    let rules = []
    for part in parts {
      let known = fields(field(part, "properties"))
      if known.get(name) is Some(rule) {
        rules.push(rule)
      } else if fields(part).get("additionalProperties") is Some(extra) {
        rules.push(extra)
      }
    }
    let ty = intersect_rules(ctx, rules)
    if ty == "never" && required {
      return Some(if explicit { "never" } else { other })
    }
    props.push(property(name, ty, optional=!required))
    if !closed && !extras.is_empty() {
      index_types.push(ty)
      if !required {
        index_types.push("undefined")
      }
    }
  }
  if !closed {
    index_types.push(intersect_rules(ctx, extras))
    props.push("[key: string]: " + index_types.join(" | "))
  }
  let object = if props.is_empty() {
    "Record<string, never>"
  } else {
    record(props)
  }
  Some(if explicit { object } else { "(" + other + " | " + object + ")" })
}

///|
fn intersect_rules(ctx : Projection, rules : Array[Json]) -> String raise {
  let doc = ctx.doc
  if rules.contains(false) {
    return "never"
  }
  if rules.is_empty() {
    return "unknown"
  }
  if rules.length() == 1 {
    return schema(ctx, rules[0])
  }
  let mut kind = ""
  for rule in rules {
    let rule = effective_schema(doc, rule)
    if field(rule, "nullable") == true &&
      str(field(doc, "openapi")).has_prefix("3.0.") {
      continue
    }
    if field(rule, "type") is String(t) {
      let category = if t == "integer" { "number" } else { t }
      if kind != "" && kind != category {
        return "never"
      }
      kind = category
    }
  }
  if literal_projection(doc, { "allOf": rules }) is Some(ty) {
    return ty
  }
  rules.map(rule => schema(ctx, rule)).join(" & ")
}
