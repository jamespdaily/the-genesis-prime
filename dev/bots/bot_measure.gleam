//// The bot measure's rules: the twelve class-and-faction rows, the checkpoints of the
//// tutorial script's route, how far a bot got along it, and the comparison of a run
//// with the committed baseline.

import genesis_prime/data/table/character_creation.{type CharacterCreation}
import genesis_prime/platform/socket/frame.{type Frame}

/// One fact the server's frames can show about how far the script got.
pub type Checkpoint {
  /// The 0x1BC that joins the zone channel ends the entry.
  Entered
  /// A 0x35C told this quest in this state.
  QuestTold(quest_id: Int, state: Int)
  /// A 0x361 credited this objective slot of the quest.
  ObjectiveCredited(quest_id: Int, objective_index: Int)
  /// The last 0xAD put the player in this world.
  Landed(world_id: Int)
}

/// The name of the route the script plays.
pub const route_name = "tutorial_script"

/// The route's checkpoints in the order the script reaches them.
pub fn route() -> List(Checkpoint) {
  []
}

/// How many leading checkpoints of the route the frames show.
pub fn reached(frames _frames: List(Frame)) -> Int {
  panic as "stub"
}

/// How a run ended: at the route's last checkpoint, or stopped for a reason.
pub type Ended {
  Finished
  Stopped(reason: String)
}

/// One row's run: its key, the route it played, the checkpoints it reached and how it ended.
pub type Measured {
  Measured(key: String, route: String, reached: Int, ended: Ended)
}

/// One class-and-faction row of the measure and the CharacterCreation row it creates.
pub type Row {
  Row(key: String, creation_id: Int, class_id: Int, faction_id: Int)
}

/// The twelve rows: the enabled CharacterCreation rows of start 4, race 1, sex 1.
pub fn rows(creations _creations: List(CharacterCreation)) -> List(Row) {
  panic as "stub"
}

/// The baseline file's rows, or why it does not parse.
pub fn parse_baseline(text _text: String) -> Result(List(Measured), String) {
  panic as "stub"
}

/// The baseline line of a run: the text a baseline file holds for its row.
pub fn baseline_line(measured _measured: Measured) -> String {
  panic as "stub"
}

/// The table printed for a set of runs.
pub fn table(measured _measured: List(Measured)) -> String {
  panic as "stub"
}

/// Whether a run of a row holds what its baseline row holds, or why it fails.
pub fn compare_row(
  baseline _baseline: Measured,
  measured _measured: Measured,
) -> Result(Nil, String) {
  panic as "stub"
}

/// The failures of a whole run against the baseline: none when each row of `rows` is
/// held once on each side and every pair compares.
pub fn compare(
  baseline _baseline: List(Measured),
  measured _measured: List(Measured),
  rows _rows: List(Row),
) -> List(String) {
  panic as "stub"
}
