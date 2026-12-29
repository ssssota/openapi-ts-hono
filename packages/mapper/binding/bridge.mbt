// JS sends Unicode scalars and reads the result as UTF-16 code units.

///|
let input : StringBuilder = StringBuilder()

///|
let output : Ref[String] = Ref("")

///|
#export_name("put")
pub fn put(code : Int32) -> Unit {
  input.write_char(code.unsafe_to_char())
}

///|
#export_name("run")
pub fn run(rpc : Int32) -> Int32 {
  let text = input.to_string()
  output.val = if rpc == 1 {
    @mapper.respond(text)
  } else {
    @mapper.transform(text)
  }
  input.reset()
  output.val.length()
}

///|
#export_name("get")
pub fn get(i : Int32) -> Int32 {
  output.val[i].to_int()
}
