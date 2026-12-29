///|
extern "C" fn frame_size() -> Int32 = "frame_size"

///|
#borrow(data)
extern "C" fn read_frame(data : Bytes, size : Int32) -> Int32 = "read_frame"

///|
#borrow(data)
extern "C" fn write_frame(data : Bytes, size : Int32) -> Unit = "write_frame"

///|
fn main {
  while true {
    let size = frame_size()
    if size <= 0 {
      break
    }
    let data = Bytes::make(size, 0)
    if read_frame(data, size) == 0 {
      break
    }
    let response = @mapper.respond(@utf8.decode_lossy(data))
    if response != "" {
      let bytes = @utf8.encode(response)
      write_frame(bytes, bytes.length())
    }
  }
}
