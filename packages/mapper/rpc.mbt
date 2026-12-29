///|
pub fn respond(input : String) -> String {
  let request = @json.parse(input) catch {
    _ => return rpc_error(Json::null(), -32700, "Invalid JSON")
  }
  guard request is Object(fields) else {
    return rpc_error(Json::null(), -32600, "Invalid request")
  }
  guard fields.get("id") is Some(id) else { return "" }
  let result : Json = match fields.get("method") {
    Some(String("initialize")) => {
      let encoding = match request {
        { "params": { "positionEncodings": Array(encodings), .. }, .. } if encodings.contains(
            "utf-16",
          ) => "utf-16"
        _ => "utf-8"
      }
      { "positionEncoding": encoding, "diagnosticSource": "openapi" }
    }
    Some(String("openProject")) => Json::empty_object()
    Some(String("closeProject")) => Json::null()
    Some(String("transform")) =>
      match request {
        { "params": { "content": String(content), .. }, .. } =>
          transform_result(content)
        _ => return rpc_error(id, -32602, "Missing content")
      }
    _ => return rpc_error(id, -32601, "Unknown method")
  }
  let reply : Json = { "jsonrpc": "2.0", "id": id, "result": result }
  reply.stringify()
}

///|
fn rpc_error(id : Json, code : Int32, message : String) -> String {
  let reply : Json = {
    "jsonrpc": "2.0",
    "id": id,
    "error": { "code": code, "message": message },
  }
  reply.stringify()
}

///|
pub fn transform(content : String) -> String {
  transform_result(content).stringify()
}

///|
fn transform_result(content : String) -> Json {
  try {
    let doc = @moonyaml.loads(content)
    { "extension": ".ts", "text": generate(doc) }
  } catch {
    e =>
      {
        "extension": ".ts",
        "text": "export {};",
        "diagnostics": [
          { "start": 0, "length": 0, "messageText": e.to_string(), "code": 1 },
        ],
      }
  }
}
