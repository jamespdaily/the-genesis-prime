//// A raw handle opened for a truncating write and written later, as the call of a killed sampler
//// can be: the open empties the file at once and the bytes come when the write does.

/// An open write-only raw handle.
pub type Handle

/// Opens `file` for writing, which empties it, and returns the handle.
@external(erlang, "slot_pipe_ffi", "open_late")
pub fn open(file: String) -> Handle

/// Writes the bytes through the handle.
@external(erlang, "slot_pipe_ffi", "write_late")
pub fn write(handle: Handle, bytes: BitArray) -> Nil

@external(erlang, "slot_pipe_ffi", "close_late")
pub fn close(handle: Handle) -> Nil
