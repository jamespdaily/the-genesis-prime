//// A stub: the generated record of one mission of message 0x06B5 replaces this module.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

pub type PathMissionProgress {
  PathMissionProgress(
    path_mission_id: Int,
    completed: Int,
    field_3: Int,
    field_4: Int,
  )
}

pub fn write(
  writer _writer: Writer,
  record _record: PathMissionProgress,
) -> Writer {
  panic as "the record of 0x06B5's missions is not generated yet"
}

pub fn read(
  _reader: Reader,
) -> Result(#(PathMissionProgress, Reader), DecodeError) {
  panic as "the record of 0x06B5's missions is not generated yet"
}
