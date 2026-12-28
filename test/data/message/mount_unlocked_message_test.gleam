//// 0x129, the message of a new mount. Expected values come from the client's reader
//// `0x140080d30`: one Spell4 id of 18 bits.

import genesis_prime/data/message/mount_unlocked.{MountUnlocked}
import support/message_support
import tools/owned_test

pub fn the_mount_message_has_the_clients_layout_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(body) = mount_unlocked.encode(MountUnlocked(spell4_id: 18_990))
    as "0x129 encodes"
  assert body == message_support.packed([#(18, 18_990)])
}
