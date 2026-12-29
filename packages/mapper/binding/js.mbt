///|
#export_name("transform")
pub fn transform(text : String) -> String {
  @mapper.transform(text)
}

///|
#export_name("respond")
pub fn respond(text : String) -> String {
  @mapper.respond(text)
}
