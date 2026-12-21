//// Lists the frames the server wrote in recorded sittings, one line each, for
//// the client's own reader to judge them
//// (`.claude/skills/decoding-the-client/scripts/frame_sweep.py`). Not built yet.

/// What a folder gave: the printed line of each frame, the sentences for
/// standard error, and the status: 0 when the folder read and was not refused.
pub type Swept {
  Swept(lines: List(String), messages: List(String), status: Int)
}

/// Reads one folder; a folder refused for its client build lists no frame.
pub fn swept(folder: String) -> Swept {
  let _ = folder
  Swept(lines: [], messages: [], status: 0)
}

pub fn main() -> Nil {
  Nil
}
