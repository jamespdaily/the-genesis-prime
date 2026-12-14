//// What world entry sends of the day's rotation essence 0x07CA (`genesis_prime/character/world_entry`).
//// Expected values come from these places.
//// - `opcode.0x7ca.lifetime`: the client keeps the reward object in its game object, which a
////   play makes new and the Holocrypt's join keeps, and its expiries are uninitialised until
////   the first 0x07CA; the Dialog window draws from what is held and nothing redraws on the
////   update, so the first draw needs the rotation already held.
//// - The place within the burst is the server's: right after the Good contracts 0x0252, whose
////   reset time (the quest log's told reset) also keys the day's pick.
//// - `RewardRotationEssence.minPlayerLevel` is 50 on every row, so a level 49 character has no
////   essence to list.
//// - The entry's time is Thursday 2025-04-24 20:26:40 UTC (`world_entry_support.now`), so the
////   reset the quest log tells is that day's, Thursday 10:00 UTC (1_745_488_800).

import character/world_entry_support as support
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reward/reward_rotation
import genesis_prime/data/message/good_contracts
import genesis_prime/data/message/reward_rotation as reward_rotation_message
import genesis_prime/platform/step/step
import gleam/list
import shared/creature/spawn_support
import support/character_tables
import tools/owned_test
import unit/cast/cast_support

const thursday_reset = 1_745_488_800

pub fn a_play_sends_the_rotation_after_the_good_contracts_and_a_join_sends_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let play_at = fn(level) {
    let character = support.character(class: 4, faction: 166, level:)
    let #(effects, _) = support.entry(tables:, character:)
    support.frames_of(effects:)
  }
  let play = play_at(50)
  let ids = cast_support.ids(frames: play)
  assert list.drop_while(ids, fn(id) { id != good_contracts.message_id })
    |> list.take(2)
    == [good_contracts.message_id, reward_rotation_message.message_id]
    as "a level 50 play sends 0x07CA right after 0x0252"
  let rotation =
    support.only_frame(
      frames: play,
      message_id: reward_rotation_message.message_id,
    )
  let assert Ok(told) = reward_rotation_message.decode(rotation.body)
    as "the play's 0x07CA decodes"
  assert list.map(told.entries, fn(entry) { entry.content_id })
    == [41, 42, 43, 44]
    as "one entry for each content of type 2"
  assert list.all(told.entries, fn(entry) {
    entry.entry_id == thursday_reset && entry.kind == 2
  })
    as "each entry's id is the told reset, Thursday 10:00 UTC, and its kind is 2"
  let at_ms = step.unix_milliseconds(now: support.now())
  let assert quest_log.Reset(log: quests_told, ..) =
    quest_log.reset_due(
      log: quest_log.empty(),
      numbers: spawn_support.numbers,
      now: support.now(),
    )
    as "the play's time is past a reset, so the log is told one"
  assert [rotation]
    == reward_rotation.frames_at(
      tables:,
      numbers: spawn_support.numbers,
      quests: quests_told,
      level: 50,
      at_ms:,
      content_type: 2,
    )
    as "the play's frame is the answer to a type 2 ask at the same instant"
  assert !list.contains(
    cast_support.ids(frames: support.rejoining(
      class_id: 4,
      entered_at: 50,
      risen_to: 50,
    )),
    reward_rotation_message.message_id,
  )
    as "a join from inside the world sends none: the game object keeps the rotation"
  assert !list.contains(
    cast_support.ids(frames: play_at(49)),
    reward_rotation_message.message_id,
  )
    as "a level 49 character has no essence open, so no frame"
  Nil
}
