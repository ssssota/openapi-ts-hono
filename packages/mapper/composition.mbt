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
          if !values.contains(v) {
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
  if legacy && fields(s).contains("$ref") && fields(s).length() > 1 {
    return None
  }
  for key, constraint in fields(s) {
    match key {
      "title"
      | "description"
      | "default"
      | "examples"
      | "example"
      | "nullable" => ()
      "const" => if constraint != v { return Some(false) }
      "enum" => if !items(constraint).contains(v) { return Some(false) }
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
        if !types.contains(kind) {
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
            if !m.contains(str(name)) {
              return Some(false)
            }
          }
        }
      "properties" | "additionalProperties" =>
        if v is Object(m) {
          let known = fields(field(s, "properties"))
          for name, child in m {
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
    if fields(value).length() > 1 &&
      str(field(doc, "openapi")).has_prefix("3.0.") {
      return false
    }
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
fn intersect_objects(doc : Json, value : Json) -> String? raise {
  let parts = []
  if !collect_objects(doc, value, parts, 0) {
    return None
  }
  let keys : Map[String, Bool] = Map([])
  let mut explicit = false
  let mut closed = false
  for part in parts {
    if field(part, "type") == "object" {
      explicit = true
    }
    if field(part, "additionalProperties") == false {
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
  if !closed && parts.any(p => field(p, "additionalProperties") is Object(_)) {
    return None
  }
  if !explicit && !closed && keys.is_empty() {
    return None
  }
  let props = []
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
    let ty = intersect_rules(doc, rules)
    if ty == "never" && required {
      return Some(if explicit { "never" } else { other })
    }
    props.push(property(name, ty, optional=!required))
  }
  if !closed {
    props.push("[key: string]: unknown")
  }
  let object = if props.is_empty() {
    "Record<string, never>"
  } else {
    record(props)
  }
  Some(if explicit { object } else { "(" + other + " | " + object + ")" })
}

///|
fn intersect_rules(doc : Json, rules : Array[Json]) -> String raise {
  if rules.contains(false) {
    return "never"
  }
  if rules.is_empty() {
    return "unknown"
  }
  if rules.length() == 1 {
    return schema(doc, rules[0])
  }
  let mut kind = ""
  for rule in rules {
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
  rules.map(rule => schema(doc, rule)).join(" & ")
}
