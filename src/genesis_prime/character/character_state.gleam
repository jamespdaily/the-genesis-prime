//// The player character's own state, which world entry sends once in message
//// 0x025E right after 0x19B. The client's handler keeps every field and then
//// raises `CharacterCreated`, which the class resource bar and about 25 other
//// addons wait for (`lua.event.CharacterCreated`, `opcode.0x25e`).
////
//// ```
//// the character's experience (saved, or the least of its level: genesis_prime/character/experience)
//// Character.class  ─▶ Class row ─▶ item_proficiencies (startingItemProficiencies)
//// the costume the character wears ─▶ costume index, -1 for none
//// the character's saved active action set ─▶ the set the client plays
//// Character.input_key_set ─▶ the key set the player chose, 3 until one is chosen
//// every other field          ─▶ 0 or empty
//// ```
////
//// - **Experience** is the character's own, given by world entry: the experience its
////   last save kept, or the least experience of its level when none was saved, so
////   the client's progress shows the level the character is
////   (`opcode.0x25e.safe_body`, GetLevelForExperience `0x140029820`). World entry
////   refuses a level with no XpPerLevel row before the map is asked
////   (genesis_prime/character/experience).
//// - **Item proficiencies** are the class's `Class.startingItemProficiencies`; the
////   client's proficiency test fails every ItemProficiency row with a mask when
////   the mask is 0 (`0x1403ca2b0`). The load requires a Class row for each
////   playable class (`requirements`).
//// - **The costume index** is the one the character wears, else the client's own start value
////   for a new game object, -1 (the value 0 would make the first costume slot the active one)
////   (`0x1403e1400`, `opcode.0x25e.safe_body`).
//// - **The active action set** is the one the character saved, 0 to 3, which the
////   client plays from then on (a value of 4 or more empties the action bar)
////   (`opcode.0x25e.safe_body`).
//// - **The input key set** is the kind the character chose (3 the account's, 4 its own) and 3
////   until it chooses (`opcode.0x571`, `opcode.0x25e`).
//// - **The 15 currencies** are what the character holds, credits first
////   (genesis_prime/character/item/currency, `opcode.0x25e`).
//// - **The supply satchel's counts** are the character's saved counts by material id: 512 values
////   of 16 bits, the count of material i at index i (genesis_prime/character/item/supply_satchel,
////   `opcode.0x25e`).
//// - **The reputations** are the character's saved standings, by faction id
////   (genesis_prime/character/reputation_standing, `0x1403cab70`).
//// - **Sent as 0 or empty**, each the client's value for a character with none of
////   it (`opcode.0x25e.safe_body`): the held items (world entry sends them in
////   0x111), the money trade limit, the rest experience, the
////   elder points, the periodic elder points, the attribute points, the bonus AMP
////   power, the bonus ability tier points, no unlocked AMPs (the client's list
////   holds at most 54), no pets, the bind point, the PvP flag time
////   left (0 is no flag), the gear score, no PvP server, no
////   character entitlements and the matching word, which the client's code gives
////   no use.

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/reputation_standing.{type Standings}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/player_character_state.{PlayerCharacterState}
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{type ClassId, ClassId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type Character, type HeldMaterial}
import genesis_prime/shared/spell/class_resource
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// The costume index of a player who wears none: -1, all 32 bits set.
const no_costume = 0xFFFFFFFF

/// The load's check that the Class rows 0x025E reads exist, so a client without
/// one fails the server's start: a row for each playable class.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "the server's playable classes",
      column: "Class id",
      to_table: "Class",
      missing: fn(tables) {
        list.filter(class_resource.playable_class_ids(), fn(class_id) {
          result.is_error(class.get(tables:, id: ClassId(class_id)))
        })
      },
    ),
  ]
}

/// The mask of item proficiencies the class starts with, which 0x025E tells the
/// client and the equip check reads (`Class.startingItemProficiencies`).
pub fn item_proficiencies(
  tables tables: table_store.Tables,
  class_id class_id: ClassId,
) -> Int {
  let assert Ok(class_row) = class.get(tables:, id: class_id)
    as "character creation makes only playable classes, and the load requires a Class row for each"
  class_row.starting_item_proficiencies
}

/// 0x025E for the character at its class with its `experience`, the `rest_experience` pool
/// (the word the client's GetRestXp reads, `opcode.0x25e`), `currencies`, `standings` and the
/// supply satchel's `materials`, the class's item proficiencies, the client's start values, the
/// set the character plays, the index of the costume it wears (`costume_index`, -1 for `None`),
/// and every other field 0 or empty.
pub fn frame(
  tables tables: table_store.Tables,
  character character: Character,
  experience experience: Int,
  rest_experience rest_experience: Int,
  currencies currencies: Currencies,
  standings standings: Standings,
  materials materials: List(HeldMaterial),
  bind_point bind_point: Int,
  active_action_set active_action_set: Int,
  costume_index costume_index: Option(Int),
) -> Frame {
  let body =
    bit_stream.must(
      PlayerCharacterState(
        held_items: [],
        currencies: currency.bytes(currencies:),
        money_trade_limit: 0,
        experience:,
        rest_experience:,
        item_proficiencies: item_proficiencies(
          tables:,
          class_id: character.class_id,
        ),
        elder_points: 0,
        periodic_elder_points: 0,
        active_action_set:,
        bonus_amp_power: 0,
        bonus_ability_tier_points: 0,
        reputations: reputation_standing.list_of(standings:),
        pets: [],
        input_key_set: character.input_key_set,
        bind_point:,
        costume_index: option.unwrap(costume_index, no_costume),
        attribute_points: 0,
        pvp_flag_time_left_ms: 0,
        unlocked_amps: [],
        supply_satchel_counts: supply_satchel.counts_bytes(held: materials),
        gear_score: 0,
        is_pvp_server: 0,
        matching_map_mask: 0,
        character_entitlements: [],
      ),
      player_character_state.encode,
    )
  Frame(message_id: player_character_state.message_id, body:)
}
