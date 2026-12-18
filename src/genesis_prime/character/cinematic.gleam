//// The client's cinematic messages (0x71D to 0x721): the server plays no cinematic, so it
//// takes none of them. The entry below says why.

import genesis_prime/data/gap

/// What the server leaves undone about cinematics, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Cinematics",
      missing: "The server plays no cinematic, so the client's five cinematic messages (the state, the white-out finished and the three camera subject messages) have no handler; the client's tables hold only a list of cinematic ids with no scene content, and a scene's actors and camera come from server messages whose layouts are not read.",
    ),
  ]
}
