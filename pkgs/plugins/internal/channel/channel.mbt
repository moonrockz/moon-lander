///|
/// Read one frame from `reader`. It gives `None` when the stream ends before a frame,
/// and checks the header before it reads the body, so it allocates no body over `limit`.
pub async fn read_frame(
  reader : &@io.BinaryReader,
  limit : @plugins.FrameLimit,
) -> @plugins.Frame? {
  guard reader.peek() is Some(_) else { return None }
  let header = @plugins.FrameHeader::decode(
    reader.read_exactly(@plugins.FRAME_HEADER_LENGTH)[:],
    limit,
  )
  let body = if header.length() == 0 {
    b""
  } else {
    reader.read_exactly(header.length())
  }
  Some(header.decode_body(body))
}

///|
/// A writer that keeps each frame whole, also when two tasks write at the same time.
pub struct FrameWriter {
  priv writer : &@io.BinaryWriter
  priv mutex : @async.Mutex
}

///|
pub fn FrameWriter::new(writer : &@io.BinaryWriter) -> FrameWriter {
  { writer, mutex: @async.Mutex(), }
}

///|
/// Write one frame.
pub async fn FrameWriter::send(
  self : FrameWriter,
  frame : @plugins.Frame,
) -> Unit {
  self.mutex.acquire()
  defer self.mutex.release()
  self.writer.write(frame.encode()[:])
}
