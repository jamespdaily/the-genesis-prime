//// The decode of a path number into one kind (genesis_prime/data/kind/path_kind).
//// Expected values and their sources:
//// - `PlayerPathLib.PlayerPathType`: 0 Soldier, 1 Settler, 2 Scientist, 3 Explorer.
//// - `opcode.0x6b5`: the client refuses an episode for a path of 4 or more.

import genesis_prime/data/kind/path_kind.{
  Explorer, Scientist, Settler, Soldier, Unread,
}
import genesis_prime/data/table/path_episode.{PathEpisode}
import gleam/list
import tools/owned_test

pub fn each_path_number_decodes_to_its_kind_and_any_other_carries_the_number_test() -> Nil {
  use <- owned_test.run(10_000)
  let numbers = [0, 1, 2, 3, 4, 7, -1]
  assert list.map(numbers, fn(number) { path_kind.kind_of(number:) })
    == [
      Soldier,
      Settler,
      Scientist,
      Explorer,
      Unread(number: 4),
      Unread(number: 7),
      Unread(number: -1),
    ]
    as "PlayerPathLib.PlayerPathType: 0 to 3 are the four paths; any other number carries itself"
  assert list.map(
      [Soldier, Settler, Scientist, Explorer, Unread(number: 4)],
      path_kind.is_read,
    )
    == [True, True, True, True, False]
    as "opcode.0x6b5: the client refuses an episode for a path of 4 or more"
}

pub fn an_episode_row_reads_its_path_type_enum_as_a_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let row =
    PathEpisode(
      id: 1,
      localized_text_id_name: 0,
      localized_text_id_summary: 0,
      world_id: 1,
      world_zone_id: 1,
      path_type_enum: 2,
    )
  assert path_kind.of_episode(row) == Scientist
    as "PlayerPathLib.PlayerPathType: a PathEpisode row of pathTypeEnum 2 is the Scientist's"
  assert path_kind.of_episode(PathEpisode(..row, path_type_enum: 9))
    == Unread(number: 9)
    as "a pathTypeEnum above 3 is no path the client reads"
}
