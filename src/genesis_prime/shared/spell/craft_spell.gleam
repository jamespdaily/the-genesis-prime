//// The craft cast: what the client's Craft button starts for a plain recipe at a station, and
//// what it casts to finish a grid or a circuit craft.
////
//// - The spell is the dataint0 of GameFormula 417 (`0x1405a3ca0`), Spell4 70386, a cast of
////   2.5 s whose one effect is the CraftItem of Spell4Effects type 49.
//// - A recipe is plain when its TradeskillSchematic2 flags hold bit 8 and its tradeskill is
////   not 22 (`0x1405a1970`: the client casts for such a recipe and sends 0x852 with the cast's
////   id; the other recipes it sends as 0x851 or as 0x852 with cast id 0).
//// - A recipe is crafted in the grid when it is not plain and its tradeskill's flags hold bit
////   8 (`0x1405a1970`, `Tradeskill.flags`): the client sends 0x851 to start it, and casts the
////   same spell before the 0x850 that finishes it.
//// - A recipe is a circuit craft when its tradeskill's flags hold bit 4 (`0x14059c630`). Its
////   start is the client's 0x852 with cast id 0, and it casts the same spell before the 0x84f
////   that finishes it. One whose schematic flags hold bit 4 is universal, which the server does
////   not build (`0x1405a1ee0`).

import gleam/bool
import gleam/int
import gleam/result

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft_result.{
  type TradeskillCraftResult, TradeskillCraftResult,
}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  GameFormulaId, TradeskillId, TradeskillSchematic2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The flag the client's craft check reads for a plain recipe (`0x1405a1970`).
const plain_flag = 8

/// The Tradeskill flag of coordinate crafting, the grid (`Tradeskill.flags`).
const grid_flag = 8

/// The Tradeskill flag of circuit crafting (`0x14059c630`).
const circuit_flag = 4

/// The TradeskillSchematic2 flag of a universal recipe (`0x1405a1ee0`).
const universal_flag = 4

/// The tradeskill whose recipes the client crafts in the grid, never as a plain craft.
const grid_tradeskill = 22

/// What a unit tells its character of the finish cast it runs, the client's cast of the craft
/// spell that it starts before it sends a grid craft's 0x850 or a circuit craft's 0x84f. The
/// character takes it only from the unit
/// it is attached to, and a `Landed` or a `Broke` only for the cast it holds pinned.
pub type FinishCast {
  FinishCast(client_cast_id: Int, event: FinishEvent)
}

/// What happened to a finish cast.
pub type FinishEvent {
  /// The cast began, for the recipe the client named.
  Began(tradeskill_schematic2_id: Int)
  /// The cast of a circuit craft's finish began, with all the client's 0x84f says.
  BeganCircuit(press: TradeskillCircuitFinish)
  /// The cast's last go: the craft is finished at the station it began at.
  Landed(station_unit_id: Int)
  /// The cast ended before its last go.
  Broke
}

/// How near a finish's marker lies to a hidden circle: the client's
/// CodeEnumCraftingDiscoveryHotCold, 0 to 2 in this order
/// (`CraftingLib.CodeEnumCraftingDiscoveryHotCold`).
pub type Heat {
  Cold
  Warm
  Hot
}

/// Where the hidden circle lies from the marker: the client's CodeEnumCraftingDirection, 1 to 8
/// in this order, north toward a rising Y (`CraftingLib.CodeEnumCraftingDirection`).
pub type Direction {
  North
  NorthEast
  East
  SouthEast
  South
  SouthWest
  West
  NorthWest
}

/// What a result tells of the hidden circles: nothing, or how near and which way the nearest is.
/// A direction comes with every heat, as the client's window joins the two into one sprite name
/// (`CraftingGrid.lua` 340).
pub type Hint {
  NoHint
  Hint(heat: Heat, direction: Direction)
}

/// Whether a saved craft passed, with what it tells of the hidden circles, or failed, which tells
/// none.
pub type Outcome {
  Passed(hint: Hint)
  Failed
}

/// What the cast rule needs to know of the recipe a press names: whether the server builds its
/// craft, and why not when it does not.
pub type Verdict {
  Buildable
  NotBuilt(why: String)
  /// A recipe that is no plain one: a press of it that casts is not built, and one with no cast
  /// is the start of a craft that the character judges.
  NotPlain(why: String)
}

/// Whether a recipe is a plain one: its flags hold bit 8 and its tradeskill is not 22.
pub fn is_plain(schematic schematic: TradeskillSchematic2) -> Bool {
  int.bitwise_and(schematic.flags, plain_flag) != 0
  && schematic.trade_skill_id != grid_tradeskill
}

/// Whether a recipe is crafted in the grid: not plain, of a tradeskill whose flags hold bit 8.
pub fn is_grid(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Bool {
  !is_plain(schematic:) && has_coordinates(tables:, schematic:)
}

/// Whether the recipe is a circuit craft the server builds: of a circuit tradeskill, not plain,
/// not universal, no variant, and one that makes an item (222 rows of tier 6 and flags 16 name
/// no output and a count of 0).
pub fn is_circuit(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Bool {
  is_of_a_circuit_tradeskill(tables:, schematic:)
  && !is_plain(schematic:)
  && int.bitwise_and(schematic.flags, universal_flag) == 0
  && schematic.tradeskill_schematic2_id_parent == 0
  && schematic.output_count > 0
}

/// Whether the recipe's tradeskill builds its items round a power core: its flags hold bit 4.
pub fn is_of_a_circuit_tradeskill(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Bool {
  has_tradeskill_flag(tables:, schematic:, flag: circuit_flag)
}

/// Whether the recipe's tradeskill crafts by coordinates: its flags hold bit 8.
pub fn has_coordinates(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
) -> Bool {
  has_tradeskill_flag(tables:, schematic:, flag: grid_flag)
}

fn has_tradeskill_flag(
  tables tables: table_store.Tables,
  schematic schematic: TradeskillSchematic2,
  flag flag: Int,
) -> Bool {
  tradeskill.get(tables:, id: TradeskillId(schematic.trade_skill_id))
  |> result.map(fn(skill) { int.bitwise_and(skill.flags, flag) != 0 })
  |> result.unwrap(False)
}

/// The verdict on the finish cast of a grid craft of `schematic_id`: only a recipe of the table
/// that is crafted in the grid is built.
pub fn grid_verdict(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Verdict {
  finish_verdict(tables:, schematic_id:, built: is_grid, kind: "grid")
}

/// The verdict on the finish cast of a circuit craft of `schematic_id`.
pub fn circuit_verdict(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Verdict {
  finish_verdict(tables:, schematic_id:, built: is_circuit, kind: "circuit")
}

fn finish_verdict(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
  built built: fn(table_store.Tables, TradeskillSchematic2) -> Bool,
  kind kind: String,
) -> Verdict {
  case row(tables:, schematic_id:) {
    Error(refused) -> refused
    Ok(schematic) ->
      case built(tables, schematic) {
        True -> Buildable
        False ->
          NotBuilt(why: named(schematic_id) <> " is no " <> kind <> " recipe")
      }
  }
}

/// The recipe a press names, or the verdict on a press that names none.
fn row(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Result(TradeskillSchematic2, Verdict) {
  tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(schematic_id))
  |> result.replace_error(NotBuilt(
    why: named(schematic_id) <> " is no row of the table",
  ))
}

/// The recipe as a verdict names it: its table and its row.
fn named(schematic_id: Int) -> String {
  "TradeskillSchematic2 " <> int.to_string(schematic_id)
}

/// The most crafts the client asks for in one request: GameFormula 1091's dataint0
/// (`0x1405e47c0`), and 1 in tables without the row.
pub fn most_crafts(tables tables: table_store.Tables) -> Int {
  game_formula.get(tables:, id: GameFormulaId(crafts_formula))
  |> result.map(fn(row) { row.dataint0 })
  |> result.unwrap(1)
}

const crafts_formula = 1091

/// The verdict on a press of `schematic_id` for `count` crafts: only a recipe of the table that
/// is plain is built, for 1 to `most_crafts`. The character holds what the recipe's own limit
/// is read from, and refuses a count above it (`craft.most_at_once`).
pub fn verdict(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
  count count: Int,
) -> Verdict {
  let recipe = named(schematic_id)
  case row(tables:, schematic_id:) {
    Error(refused) -> refused
    Ok(schematic) ->
      case is_plain(schematic:), count >= 1 && count <= most_crafts(tables:) {
        False, _ -> NotPlain(why: recipe <> " is no plain recipe")
        True, True -> Buildable
        True, False ->
          NotBuilt(
            why: recipe <> " for " <> int.to_string(count) <> " crafts at once",
          )
      }
  }
}

/// The 0x853 that tells the client a craft it began made nothing: pass 0 with no item, no
/// experience and no count, hot or cold 3 (the none the client's reader holds) and no returned
/// materials. A marked guess from the client's Lua (`TradeskillSchematics.lua:577-580`,
/// `CraftingResume.lua:58-70`): the client keeps the craft pending until a 0x853 arrives, so
/// every craft that ends without its last go, or whose last go the character refuses, sends it.
///
/// A schematic id of more than 15 bits is no row the client holds, and its field cannot carry
/// it: the answer is no frame.
pub fn failed_frames(schematic_id schematic_id: Int) -> List(Frame) {
  use <- bool.guard(when: schematic_id >= 32_768, return: [])
  [
    result_frame(
      TradeskillCraftResult(
        pass: 0,
        schematic_id:,
        item2_id: 0,
        field_4: 0,
        hot_or_cold: 3,
        direction: 0,
        experience: 0,
        returned_materials: [],
      ),
    ),
  ]
}

/// The 0x853 that tells the client a craft made `item2_id` and gave `experience`: pass 1, with
/// what the craft tells of a hidden circle (`hint`). The reader's fourth value is written 0 (open
/// in the schema).
pub fn passed_frame(
  schematic_id schematic_id: Int,
  item2_id item2_id: Int,
  experience experience: Int,
  hint hint: Hint,
) -> Frame {
  made_frame(pass: 1, schematic_id:, item2_id:, experience:, hint:)
}

/// The 0x853 of a failed circuit craft: pass 0, with the fail item it gave and its experience.
pub fn failed_item_frame(
  schematic_id schematic_id: Int,
  item2_id item2_id: Int,
  experience experience: Int,
) -> Frame {
  made_frame(pass: 0, schematic_id:, item2_id:, experience:, hint: NoHint)
}

fn made_frame(
  pass pass: Int,
  schematic_id schematic_id: Int,
  item2_id item2_id: Int,
  experience experience: Int,
  hint hint: Hint,
) -> Frame {
  let #(hot_or_cold, direction) = hint_words(hint)
  result_frame(
    TradeskillCraftResult(
      pass:,
      schematic_id:,
      item2_id:,
      field_4: 0,
      hot_or_cold:,
      direction:,
      experience:,
      returned_materials: [],
    ),
  )
}

/// 0x853's hot or cold value and direction (`CraftingLib.CodeEnumCraftingDiscoveryHotCold`,
/// `CraftingLib.CodeEnumCraftingDirection`): 3 and 0 where a craft tells neither.
fn hint_words(hint: Hint) -> #(Int, Int) {
  case hint {
    NoHint -> #(3, 0)
    Hint(heat:, direction:) -> #(
      case heat {
        Cold -> 0
        Warm -> 1
        Hot -> 2
      },
      case direction {
        North -> 1
        NorthEast -> 2
        East -> 3
        SouthEast -> 4
        South -> 5
        SouthWest -> 6
        West -> 7
        NorthWest -> 8
      },
    )
  }
}

fn result_frame(result result: TradeskillCraftResult) -> Frame {
  Frame(
    message_id: tradeskill_craft_result.message_id,
    body: bit_stream.must(result, tradeskill_craft_result.encode),
  )
}
