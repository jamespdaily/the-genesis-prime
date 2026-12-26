//// The player's repair at the open vendor.

import genesis_prime/data/message/vendor_repair_done
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The frame that says a repair is done.
pub fn done_frame() -> Frame {
  Frame(message_id: vendor_repair_done.message_id, body: <<>>)
}
