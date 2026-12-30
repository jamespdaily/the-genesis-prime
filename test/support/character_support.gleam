//// What the tests of creating a character share. Character rows for the tests
//// that need a character in a database: one insert with the same race,
//// gender, faction, level, world, zone and position for each row, so a test
//// varies only the name, the class and the path it checks. One valid create
//// request, which a test varies with a record update, and the one result a
//// create, a delete or a rename answers with, decoded.

import genesis_prime/character/character
import genesis_prime/data/message/create_character.{
  type CreateCharacter, CreateCharacter,
}
import genesis_prime/data/message/create_character_result.{
  type CreateCharacterResult,
}
import genesis_prime/data/message/delete_character_result.{
  type DeleteCharacterResult,
}
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/rename_character_result.{
  type RenameCharacterResult,
}
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/id.{type Item2Id, ClassId, Item2Id, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{Novice, Veteran}
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type AccountId, type NewCharacter, type NewItem, AccountId, NewItem, NewStack,
}
import genesis_prime/root/server
import genesis_prime/shared/item/appearance
import genesis_prime/shared/item/loadout
import genesis_prime/shared/player/character_creation
import genesis_prime/unit/creature/creature_registry
import genesis_prime/unit/movement/movement
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog
import root/ask_support
import support/driven_time
import support/novice_tables
import support/number_support
import support/place_support
import tools/mark_rename/sql as mark_rename_sql
import tools/open_wait

/// The unlocked paths of a character that has unlocked none but its own: path n is bit n.
pub fn only_its_own_path(character character: store.Character) -> Int {
  int.bitwise_shift_left(1, character.path)
}

/// The session epoch with this number, for a test whose number is 1 or more.
pub fn epoch(number number: Int) -> store.SessionEpoch {
  let assert Ok(epoch) = store.session_epoch(number)
    as "the test's epoch is 1 or more"
  epoch
}

/// Why an insert gave no row.
pub type Refused {
  /// The table's constraint of this name refused the row.
  Refused(constraint: String)
  /// The insert failed for another reason.
  NotAConstraint
}

/// Inserts one character row for the account, and gives its id or why the
/// table refused it.
pub fn try_insert(
  pool pool: pog.Connection,
  account account: AccountId,
  name name: String,
  class_id class_id: Int,
  path path: Int,
) -> Result(Int, Refused) {
  try_insert_at_level(pool:, account:, name:, class_id:, path:, level: 9)
}

/// The same with the level the character is stored at, which the other tests give 9.
pub fn try_insert_at_level(
  pool pool: pog.Connection,
  account account: AccountId,
  name name: String,
  class_id class_id: Int,
  path path: Int,
  level level: Int,
) -> Result(Int, Refused) {
  let AccountId(account_id) = account
  pog.query(
    "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) values ($1, $2, 1, 3, $3, 166, $5, $4, 1387, 1100, 1.5, 2.5, 3.5, 1 << $4::smallint::int) returning character_id",
  )
  |> pog.parameter(pog.int(account_id))
  |> pog.parameter(pog.text(name))
  |> pog.parameter(pog.int(class_id))
  |> pog.parameter(pog.int(path))
  |> pog.parameter(pog.int(level))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(pool)
  |> result.map_error(fn(error) {
    case error {
      pog.ConstraintViolated(constraint:, ..) -> Refused(constraint:)
      pog.ConnectionUnavailable
      | pog.QueryTimeout
      | pog.PostgresqlError(..)
      | pog.UnexpectedArgumentCount(..)
      | pog.UnexpectedArgumentType(..)
      | pog.UnexpectedResultType(..) -> NotAConstraint
    }
  })
  |> result.map(fn(returned) {
    let assert [id] = returned.rows as "one row inserted"
    hold_novice_set(pool:, character_id: id, class_id:)
    id
  })
}

/// Stores the Novice set of the Dominion character's class (the faction the
/// inserted row has) at location 0, as a create does, so the character enters
/// the world holding its gear. A class the client has no Dominion Novice set
/// for (the table tests store rows of any class from 1 to 20) holds nothing.
fn hold_novice_set(
  pool pool: pog.Connection,
  character_id character_id: Int,
  class_id class_id: Int,
) -> Nil {
  case novice_tables.set_of(class_id:, faction_id: 166) {
    Error(Nil) -> Nil
    Ok(set) ->
      list.each(novice_tables.equipped_of(set:), fn(pair) {
        let assert Ok(_) =
          pog.query(
            "insert into character_item (character_id, item2_id, location, bag_index, stack_count) values ($1, $2, 0, $3, 1)",
          )
          |> pog.parameter(pog.int(character_id))
          |> pog.parameter(pog.int(pair.0))
          |> pog.parameter(pog.int(pair.1))
          |> pog.execute(pool)
          as "the Novice set's item was stored"
      })
  }
}

/// The place and the health a character's row holds, with the numbers that fence
/// a save: its epoch and the sequence of the last save stored. `health` is
/// `None` for NULL, nothing saved.
pub type PlaceRow {
  PlaceRow(
    world_id: Int,
    world_zone_id: Int,
    position: #(Float, Float, Float),
    rotation: #(Float, Float, Float),
    session_epoch: Int,
    save_sequence: Int,
    health: Option(Int),
  )
}

/// What the character's row holds of where it stands, of its health and of the
/// login that saved, read straight from the database.
pub fn place_row(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> PlaceRow {
  let decoder = {
    use world_id <- decode.field(0, decode.int)
    use world_zone_id <- decode.field(1, decode.int)
    use x <- decode.field(2, decode.float)
    use y <- decode.field(3, decode.float)
    use z <- decode.field(4, decode.float)
    use yaw <- decode.field(5, decode.float)
    use pitch <- decode.field(6, decode.float)
    use roll <- decode.field(7, decode.float)
    use session_epoch <- decode.field(8, decode.int)
    use save_sequence <- decode.field(9, decode.int)
    use health <- decode.field(10, decode.optional(decode.int))
    decode.success(PlaceRow(
      world_id:,
      world_zone_id:,
      position: #(x, y, z),
      rotation: #(yaw, pitch, roll),
      session_epoch:,
      save_sequence:,
      health:,
    ))
  }
  let assert Ok(returned) =
    pog.query(
      "select world_id, world_zone_id, position_x::float8, position_y::float8, position_z::float8, rotation_yaw::float8, rotation_pitch::float8, rotation_roll::float8, session_epoch, save_sequence, health from character where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decoder)
    |> pog.execute(pool)
    as "the row reads"
  let assert [row] = returned.rows as "the character has one row"
  row
}

/// Inserts one character row for the account, which the table accepts, and
/// gives its id.
pub fn insert(
  pool pool: pog.Connection,
  account account: AccountId,
  name name: String,
  class_id class_id: Int,
  path path: Int,
) -> Int {
  insert_at_level(pool:, account:, name:, class_id:, path:, level: 9)
}

/// The same with the level the character is stored at.
pub fn insert_at_level(
  pool pool: pog.Connection,
  account account: AccountId,
  name name: String,
  class_id class_id: Int,
  path path: Int,
  level level: Int,
) -> Int {
  let assert Ok(id) =
    try_insert_at_level(pool:, account:, name:, class_id:, path:, level:)
    as "the character was inserted"
  id
}

/// Marks the character with the name for a rename, as the developer tool does,
/// and checks that exactly one character has it.
pub fn mark_for_rename(pool pool: pog.Connection, name name: String) -> Nil {
  let assert Ok(returned) = mark_rename_sql.mark_for_rename(pool, name)
    as "the developer tool's query ran"
  assert list.length(returned.rows) == 1 as "one character has the name"
  Nil
}

/// A stored Dominion human male whose id is `number`, with no look and no
/// bones, saved at the place of WorldLocation2 row 51596 (the Novice start),
/// which is not the place of the live character
/// (`place_support.live_character_place`), so a test that puts the character
/// at that place sees the place it was given and not the saved one.
pub fn character(number number: Int) -> store.Character {
  store.Character(
    character_id: store.character_id(number),
    name: "Roxo Stompstone",
    gender: 0,
    race_id: RaceId(1),
    class_id: ClassId(1),
    faction_id: 166,
    level: 1,
    path: 0,
    place: Some(place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 29.128599166870117,
      y: -853.87158203125,
      z: -560.18798828125,
    )),
    look: [],
    bones: [],
    naming: store.NameStands,
    shown_title_id: 0,
    input_key_set: 3,
    pvp_flags: 0,
  )
}

/// `count` bone values as float bits, each a finite float just above 1.0
/// (0x3F800000 is 1.0 in IEEE single precision, which ReadFloat 0x14006c1c0
/// keeps as it is), so each differs from its neighbours.
pub fn bones(count: Int) -> List(Int) {
  number_support.counting(from: 1, count:)
  |> list.map(fn(index) { 0x3F800000 + index })
}

/// The items CharacterCreation row 466 gives a new character: its Novice set's
/// five armor pieces at bag indexes 0, 1, 3, 4 and 5, its shield at 15 and its
/// weapon at 16, all at location 0, a stack of 1 each (`Item2.novice_set`,
/// `CharacterCreation.itemId0` to `itemId06`, `opcode.0x111.equipped_set`).
pub fn row_466_items() -> List(NewItem) {
  [
    NewItem(Item2Id(81_359), 0, 0, 1, 0),
    NewItem(Item2Id(81_344), 0, 1, 1, 0),
    NewItem(Item2Id(81_381), 0, 3, 1, 0),
    NewItem(Item2Id(81_345), 0, 4, 1, 0),
    NewItem(Item2Id(81_380), 0, 5, 1, 0),
    NewItem(Item2Id(8534), 0, 15, 1, 0),
    NewItem(Item2Id(81_346), 0, 16, 1, 0),
  ]
}

/// A new stack of `count` at the bag slot `index` (location 1), with the words of a plain item.
pub fn plain_stack(index index: Int, count count: Int) -> store.NewStack {
  NewStack(
    location: 1,
    bag_index: index,
    stack_count: count,
    words: store.plain_words,
  )
}

/// A create request for CharacterCreation row 466 (class 1, race 1, sex 1,
/// faction 167; a PreTutorial row with no entitlement and no cost), with the
/// name, a path of 0, no look and the 46 bone values race 1, sex 1 carries
/// (opcode.0x25b.counts).
pub fn create_request(name: String) -> CreateCharacter {
  CreateCharacter(
    creation_id: 466,
    name:,
    path: 0,
    customisation_labels: [],
    customisation_values: [],
    bone_values: bones(46),
  )
}

/// A create request for CharacterCreation row 477, an Exile Medic (class 4, race 1, sex 1,
/// faction 167), as the client's bytes.
pub fn medic_create_request(name: String) -> BitArray {
  create_request_of_row(name, creation_id: 477, labels: [2, 22], values: [1, 1])
}

/// A create request for the CharacterCreation row, as the client's bytes, with the look
/// of `labels` at `values` (CharacterCustomizationLabel 22 is the Exile's skin label,
/// faction2Id 167, and 21 the Dominion's, 166).
pub fn create_request_of_row(
  name: String,
  creation_id creation_id: Int,
  labels labels: List(Int),
  values values: List(Int),
) -> BitArray {
  let assert Ok(body) =
    create_character.encode(
      CreateCharacter(
        ..create_request(name),
        creation_id:,
        path: 1,
        customisation_labels: labels,
        customisation_values: values,
      ),
    )
    as "the request encodes"
  body
}

/// Returns when the creature of World 3460, unit `unit_id`, has taken all it was
/// sent, so a timer its last step started is on the clock (as
/// `the_creature_has_taken_what_it_was_sent`, which looks in World 1387). It is for
/// a step that is not an advance, which waits for the participants itself, and for a
/// server in a node of its own, whose creatures the test's clock does not see. The
/// life is the number of the map's watch the creature was started under, which the
/// map's other starts move, so it is searched for. The settings are those of the
/// running server, whether it runs in the test's VM or in a node of its own that
/// the caller reaches.
pub fn marker_creature_settled(
  settings settings: server.Settings,
  unit_id unit_id: Int,
) -> Nil {
  creature_settled(settings:, world_id: 3460, unit_id:)
}

/// As `marker_creature_settled`, for the creature of the map of the world `world_id`.
pub fn creature_settled(
  settings settings: server.Settings,
  world_id world_id: Int,
  unit_id unit_id: Int,
) -> Nil {
  let map = MapId(world_id:, instance: 0)
  let assert Ok(run) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        settings.world.maps,
        map,
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the map is running, started by the play"
  let assert Ok(creature) =
    list.find_map(
      list.index_map(list.repeat(Nil, 200), fn(_, at) { at }),
      fn(life) {
        creature_registry.find(
          settings.world.creatures,
          map:,
          incarnation: run.incarnation,
          unit_id:,
          life:,
        )
      },
    )
    as "the placed creature runs under its address, its life one of the map's watch numbers"
  driven_time.settled(creature)
}

/// The client's enabled CharacterCreation rows of the Novice and Veteran
/// starts, the ones a player can pick: none is costume-only.
pub fn novice_and_veteran_rows(
  tables: table_store.Tables,
) -> List(creation_table.CharacterCreation) {
  list.filter(loadout.playable_rows(tables:), fn(row) {
    list.contains(
      [Novice, Veteran],
      start_place.start(enum_value: row.character_creation_start_enum),
    )
  })
}

/// The character a create of the row makes, from a request with no look and
/// the row's own bone count. The row's entitlement and cost are cleared, since
/// they gate a create and the callers read what the row makes.
pub fn new_character_of_row(
  tables tables: table_store.Tables,
  row row: creation_table.CharacterCreation,
) -> NewCharacter {
  let open =
    creation_table.CharacterCreation(
      ..row,
      entitlement_id_required: 0,
      account_currency_amount_cost: 0,
    )
  let request =
    CreateCharacter(
      ..create_request("Ab Cd"),
      creation_id: row.id,
      bone_values: list.repeat(
        0,
        appearance.bone_count(
          tables:,
          race_id: creation_table.race_id(row),
          sex: row.sex,
        ),
      ),
    )
  let assert Ok(character) =
    character_creation.check_row(tables, open, request, starting_credits: 1000)
    as {
      "a create of CharacterCreation row "
      <> int.to_string(row.id)
      <> " passes the checks"
    }
  character
}

/// The one 0x00DC among the frames a create was answered with, decoded.
pub fn create_result_in(frames: List(Frame)) -> CreateCharacterResult {
  let assert [Frame(message_id: 0x00DC, body:)] = frames
    as "opcode.0xdc: one result answers a create"
  let assert Ok(result) = create_character_result.decode(body)
    as "0x00DC decodes"
  result
}

/// The one 0x00E6 among the frames a delete was answered with, decoded.
pub fn delete_result_in(frames: List(Frame)) -> DeleteCharacterResult {
  let assert [Frame(message_id: 0x00E6, body:)] = frames
    as "opcode.0xe6: one result answers a delete"
  let assert Ok(result) = delete_character_result.decode(body)
    as "0x00E6 decodes"
  result
}

/// The one 0x014B among the frames a rename was answered with, decoded.
pub fn rename_result_in(frames: List(Frame)) -> RenameCharacterResult {
  let assert [Frame(message_id: 0x014B, body:)] = frames
    as "opcode.0x14b: one result answers a rename"
  let assert Ok(result) = rename_character_result.decode(body)
    as "0x014B decodes"
  result
}

/// Makes the stored character a Human of the Exiles, to whom an Exile broker or mailbox is not
/// hostile as it is to the support's Dominion character, and moves it to the position.
pub fn exile_at(
  pool pool: pog.Connection,
  character_id character_id: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(pool)
    as "the character is an Exile"
  move_to(pool:, character_id:, world_id:, world_zone_id:, position:)
}

/// Moves the stored character to the world and zone, at the position.
pub fn move_to(
  pool pool: pog.Connection,
  character_id character_id: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set world_id = $2, world_zone_id = $3, position_x = $4, position_y = $5, position_z = $6 where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(world_id))
    |> pog.parameter(pog.int(world_zone_id))
    |> pog.parameter(pog.float(position.0))
    |> pog.parameter(pog.float(position.1))
    |> pog.parameter(pog.float(position.2))
    |> pog.execute(pool)
    as "the character moved"
  Nil
}

/// Stores the residence the character holds, on the HousingPropertyInfo row, as the login reads
/// it (migration 0075: one row at most for a character), and gives its id.
pub fn give_residence(
  pool pool: pog.Connection,
  character_id character_id: Int,
  housing_property_info_id housing_property_info_id: Int,
) -> Int {
  let assert Ok(returned) =
    pog.query(
      "insert into residence (character_id, housing_property_info_id) values ($1, $2) returning residence_id",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(housing_property_info_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the residence is stored"
  let assert [residence_id] = returned.rows as "the insert gives the one id"
  residence_id
}

/// Stores a free decor of the HousingDecorInfo row standing on plot 0 of the character's
/// residence, at x 10, y 0.5, z 20.
pub fn place_decor(
  pool pool: pog.Connection,
  character_id character_id: Int,
  housing_decor_info_id housing_decor_info_id: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into residence_decor (residence_id, housing_decor_info_id, decor_type, plot_index, scale, position_x, position_y, position_z) select residence_id, $2, 4, 0, 1, 10, 0.5, 20 from residence where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(housing_decor_info_id))
    |> pog.execute(pool)
    as "the decor is stored"
  Nil
}

/// A player that entered World 3460, zone 6009, at (1.0, 2.0, 3.0), facing 0, 0, 0.
pub fn entered() -> movement.State {
  movement.entered(place: place_support.at(
    world_id: 3460,
    world_zone_id: 6009,
    x: 1.0,
    y: 2.0,
    z: 3.0,
  ))
}

/// The saves of the login whose epoch is 3, none asked yet.
pub fn saves() -> character.Saves {
  character.Saves(
    session_epoch: epoch(number: 3),
    return_place: None,
    copy: None,
    save_sequence: 0,
    asked: None,
    acknowledged: None,
  )
}

/// A character that has earned nothing on any path: what a new character holds.
pub const no_path_experience =
  store.PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)

/// The body of a 0x17D that splits `count` of the stack `guid` onto a place.
pub fn split_body(
  guid guid: Int,
  to to: #(Int, Int),
  count count: Int,
) -> BitArray {
  let assert Ok(body) =
    item_split.encode(ItemSplit(
      item_guid: guid,
      to: item_place.ItemPlace(location: to.0, bag_index: to.1),
      count:,
    ))
    as "a guid, a place and a count fit 0x17D"
  body
}

/// The characters as the store lists them when none holds a worn item.
pub fn unequipped(
  characters characters: List(store.Character),
) -> List(store.ListedCharacter) {
  list.map(characters, fn(character) {
    store.ListedCharacter(character:, worn: [], costume: None)
  })
}

/// The Item2 ids a character of the Dominion class holds at location 0 once `insert` has
/// stored its Novice set, in bag order; none for a class the client has no Dominion set for.
pub fn novice_worn(class_id class_id: Int) -> List(Item2Id) {
  case novice_tables.set_of(class_id:, faction_id: 166) {
    Ok(set) ->
      list.map(novice_tables.equipped_of(set:), fn(pair) { Item2Id(pair.0) })
    Error(Nil) -> []
  }
}
