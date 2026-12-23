//// The frame each piece of public event news is written as.

import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/public_event/news.{type News}

/// The frame that tells `news`.
pub fn of(_news: News) -> Frame {
  Frame(message_id: 0, body: <<>>)
}
