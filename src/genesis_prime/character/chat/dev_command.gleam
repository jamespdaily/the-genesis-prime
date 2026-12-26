//// The development chat commands: a Say line that starts with `!`, read as a
//// command when the setting `dev_commands` is on (genesis_prime/platform/game_settings),
//// and a Say line as any other when it is off. A server choice: a test tool for
//// the play container, so a tester can start a creature without a database
//// edit; every command reaches the client as the Say line it sent and a system
//// line the server answers it with.
////
//// ```
//// Say "!level 4" ─▶ chat: setting on, channel Say, text starts with `!`
////                   parse ─▶ RaiseToLevel(4) ─▶ checked(tables) ─▶ chat.RunCommand ─▶ the connection runs it
////                   parse or checked ─▶ Refusal                 ─▶ one system line (`describe`)
//// ```
////
//// - **The grammar** is `!` then a word, then its arguments, split at spaces.
////   `summon` takes one whole decimal number, a Creature2 id, and then
////   optionally a second, the level; the word is read as typed, in lower case.
////   Whether a CreatureLevel row has the level is the map's check.
////   `level` takes one whole decimal number, a level, and `xp` one, a total
////   experience; `currency` takes two, a currency type and an amount, or the
////   word `account` and two, an account currency type and a total; a number
////   has any length, so the tables refuse one too large (the account form's
////   total is refused above the column's limit by the grammar itself).
////   `go` takes a World id, a WorldZone id and x, y, z (each coordinate with an
////   optional leading `-`), or one WorldLocation2 id.
////   `item` takes one whole decimal number, an Item2 id, and then optionally a
////   second, the count, which is 1 when there is none.
////   `quest` takes one whole decimal number, a Quest2 id, and the word `done`.
////   `settle` takes no word after it.
////   `pathxp` takes one whole decimal number, an experience to add to the active path; a
////   number of any length is read, and the rule that adds it caps the total.
////   `title` takes one whole decimal number, a CharacterTitle id; a number of any length is
////   read, and the grant refuses an id that is no title. `title revoke` takes one such number
////   and takes the title back.
//// - **The tables' refusals** are `checked`'s: a level outside 1 to the highest
////   level (GameFormula 145 dataint0), an experience above the highest
////   level's minXpForLevel (its XpPerLevel row), an item with no Item2 row, a
////   proxy item and a count of 0, compared as whole numbers, a
////   quest with no Quest2 row (the client refuses a quest it has no row for,
////   FindQuestById 0xa00b0001); a currency type with no CurrencyType row (the
////   client keeps types 1 to 14 and the table has no row 8), an amount above the
////   column's 2^63 - 1 and an amount above the type's cap
////   (genesis_prime/character/item/currency `cap`); for `currency account`, an
////   account currency type with no AccountCurrencyType row (the client keeps
////   1 to 9 and 11 to 18), a total above the same column limit; for `go`, a World, WorldZone or
////   WorldLocation2 id with no row and a position outside the box the client
////   clamps a unit's drawn position to (x and z -32768 to 32768, y -2048 to 2048,
////   `0x1405b5070`), by `check_place`, which the sitting bot's `--place` calls too; a
////   whole number is held one past its limit before the comparison, so a number of
////   any length is a refusal. A named place is checked by its row's own world, zone
////   and position, as a coordinate place is.
//// - **A proxy item is refused**: the client reads its stack limit and its
////   deletable flag from another item, and the server reads the item's own row
////   (`item_property.is_proxy`, Item2 flags 0x4000), so a given one could be
////   made with a stack the client would not hold.
//// - **A word with no command**, and a command whose arguments are not what it
////   takes, are each answered with a system line, never as a Say line, so a
////   mistyped command is not said aloud to the players who see the speaker.

import genesis_prime/character/item/currency
import genesis_prime/data/gap
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/account_item
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/id.{
  type AccountCurrencyTypeId, type AccountItemId, type Creature2Id,
  type CurrencyTypeId, type Item2Id, type Quest2Id, AccountCurrencyTypeId,
  AccountItemId, Creature2Id, CurrencyTypeId, Item2Id, Quest2Id, WorldId,
  WorldLocation2Id, WorldZoneId, XpPerLevelId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_zone
import genesis_prime/data/table/xp_per_level
import genesis_prime/data/world/start_place
import genesis_prime/shared/item/item_property
import genesis_prime/shared/player/level
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// A development command.
pub type Command {
  /// `!summon <Creature2 id>` or `!summon <Creature2 id> <level>`: start that
  /// creature at the player's place and facing as a run-only spawn
  /// (genesis_prime/map/map `Summon`), at the level when there is one and
  /// else at its own minLevel.
  Summon(creature2_id: Creature2Id, level: Option(Int))
  /// `!level <n>`: raise the player's experience to the least that level has
  /// (XpPerLevel minXpForLevel), with the client's own gain and level rise.
  RaiseToLevel(level: Int)
  /// `!xp <total>`: raise the player's experience to that total, with the
  /// client's own gain and, when it crosses a level, level rise.
  RaiseToExperience(experience: Int)
  /// `!currency <type> <amount>`: set the player's total of that currency to the
  /// amount, saved at once (genesis_prime/platform/store/store `SetCurrency`), and give the client
  /// the new total (`opcode.0x919`). The total may be lower than the one held.
  SetCurrency(currency_type_id: CurrencyTypeId, amount: Int)
  /// `!currency account <AccountCurrencyType id> <total>`: set the account's total of that
  /// account currency to the total, saved at once (genesis_prime/platform/store/store
  /// `SetAccountCurrency`), and give the client the new total (`opcode.0x967`). The total may
  /// be lower than the one held.
  SetAccountCurrency(
    account_currency_type_id: AccountCurrencyTypeId,
    total: Int,
  )
  /// `!go <World id> <WorldZone id> <x> <y> <z>` or `!go <WorldLocation2 id>`:
  /// place the player at once at that place.
  Go(destination: Destination)
  /// `!item <Item2 id>` or `!item <Item2 id> <count>`: put `count` of the item
  /// in the player's bag, saved as a purchase of no cost, with the client's
  /// own loot notice.
  GiveItem(item2_id: Item2Id, count: Int)
  /// `!quest <Quest2 id> done`: complete that quest in the player's log, with the
  /// follow-ups a turn-in's completion has and none of the quest's own rewards.
  CompleteQuest(quest2_id: Quest2Id)
  /// `!settle`: settle the player on the Skyplot property, saved at once, answered with a system
  /// line; a player who already holds a residence is told so and nothing changes.
  Settle
  /// `!pathxp <amount>`: add the amount to the active path's total experience, with the
  /// client sent the new total (`opcode.0x1aa`).
  PathExperience(amount: Int)
  /// `!title <id>`: grant the character the CharacterTitle with the id, saved and sent to the
  /// client as one owned title (`opcode.0x18a`). The id is any whole number; the grant refuses
  /// one that is no title (genesis_prime/character/title_grant).
  Title(id: Int)
  /// `!title revoke <id>`: take back the title the character owns, setting the revoked flag of
  /// its saved row and sending the client the entry as revoked (`opcode.0x18a`). The id is any
  /// whole number; the revoke refuses one the character does not own.
  RevokeTitle(id: Int)
  /// `!account-item <AccountItem id>`: add one entry of the item to the account's inventory,
  /// saved at once, and send the client the new entry (`opcode.0x975`).
  AddAccountItem(account_item_id: AccountItemId)
}

/// A `!currency` total asked of the store, kept while its answer is awaited: the
/// currency type and the total the player held before it, from which the answer's
/// frames and line are made. The new total is the answer's.
pub type Grant {
  Grant(currency_type_id: Int, held: Int)
  /// The same for `!currency account`: the account currency type and the total the
  /// connection held before it.
  AccountGrant(account_currency_type_id: Int, held: Int)
}

/// What a grant is called in a line: `!currency 1` for a character's currency and
/// `!currency account 9` for an account's.
pub fn named(grant grant: Grant) -> String {
  case grant {
    Grant(currency_type_id:, ..) ->
      "!currency " <> int.to_string(currency_type_id)
    AccountGrant(account_currency_type_id:, ..) ->
      "!currency account " <> int.to_string(account_currency_type_id)
  }
}

/// Where a `!go` places the player.
pub type Destination {
  /// A World, a WorldZone and a position, each coordinate a whole number of any
  /// length until `checked` has compared it with the box.
  Coordinates(world_id: Int, world_zone_id: Int, x: Int, y: Int, z: Int)
  /// The place a WorldLocation2 row holds: its world, zone, position and facing.
  Named(world_location2_id: Int)
}

/// One of the three axes of a position.
pub type Axis {
  AxisX
  AxisY
  AxisZ
}

/// Why a `!` line is no command.
pub type Refusal {
  /// The word after `!` is no command.
  UnknownCommand
  /// The word is `account-item`, but what follows is not one whole number.
  AccountItemTakesAWholeNumber
  /// No AccountItem row has the number.
  NoAccountItemRow(account_item_id: AccountItemId)
  /// The word is `summon`, but what follows is not a whole number for the
  /// Creature2 id, or one and a level, and nothing more.
  SummonTakesACreature2Id
  /// The word is `summon` with a Creature2 id, and its second word is not a whole
  /// number.
  SummonLevelIsNotAWholeNumber
  /// The word is `level`, but what follows is not one whole number.
  LevelTakesAWholeNumber
  /// The word is `xp`, but what follows is not one whole number.
  ExperienceTakesAWholeNumber
  /// The level is below 1 or above `highest`, the highest level.
  LevelOutOfRange(level: Int, highest: Int)
  /// The experience is above `highest`, the highest level's minXpForLevel.
  ExperienceOutOfRange(experience: Int, highest: Int)
  /// The word is `currency`, but what follows is not two whole numbers, a currency
  /// type and an amount.
  CurrencyTakesATypeAndAnAmount
  /// No CurrencyType row has the number, so the client keeps no such currency
  /// (it keeps types 1 to 14, and the table has no row 8).
  CurrencyTypeIsNotKept(currency_type_id: Int)
  /// The amount is above `cap`, the most the currency holds (genesis_prime/character/item/currency `cap`).
  CurrencyAmountAboveCap(currency_type_id: Int, amount: Int, cap: Int)
  /// The amount is above `highest`, the most the character_currency amount column
  /// (a bigint) holds.
  CurrencyAmountAboveColumn(amount: Int, highest: Int)
  /// The word is `currency` and its first argument `account`, but what follows is not two
  /// whole numbers, an account currency type and a total.
  AccountCurrencyTakesATypeAndATotal
  /// No AccountCurrencyType row has the number, so the client keeps no such account
  /// currency; `kept` is the ids of the table's rows, in order.
  AccountCurrencyTypeIsNotKept(account_currency_type_id: Int, kept: List(Int))
  /// The total is above `highest`, the most the account_currency amount column (a bigint)
  /// holds.
  AccountCurrencyTotalAboveColumn(total: Int, highest: Int)
  /// The word is `go`, but what follows is not a World id, a WorldZone id and
  /// three coordinates, or one WorldLocation2 id.
  GoTakesAPlace
  /// No World row has the id.
  WorldHasNoRow(world_id: Int)
  /// No WorldZone row has the id.
  WorldZoneHasNoRow(world_zone_id: Int)
  /// No WorldLocation2 row has the id.
  WorldLocation2HasNoRow(world_location2_id: Int)
  /// The coordinate on `axis`, whole, is outside the box the client clamps a
  /// unit's drawn position to.
  PositionOutsideTheBox(axis: Axis, coordinate: Int)
  /// The word is `item`, but what follows is not a whole number for the Item2
  /// id, or one and a count, and nothing more.
  ItemTakesAnItem2IdAndACount
  /// The Item2 table has no row with the id.
  ItemHasNoRow(item2_id: Item2Id)
  /// The item is a proxy item.
  ItemIsAProxy(item2_id: Item2Id)
  /// The count is 0.
  ItemCountIsZero
  /// The word is `quest`, but what follows is not one whole number and the word
  /// `done`, and nothing more.
  QuestTakesAQuest2IdAndDone
  /// The quest has no Quest2 row.
  NoQuest2Row(quest2_id: Quest2Id)
  /// The word is `settle`, but words follow it.
  SettleTakesNoWords
  /// The word is `pathxp`, but what follows is not one whole number.
  PathExperienceTakesAWholeNumber
  /// The word is `title`, but what follows is not one whole number.
  TitleTakesAWholeNumber
  /// The words are `title revoke`, but what follows is not one whole number.
  TitleRevokeTakesAWholeNumber
}

/// Whether the text is a command line: its first UTF-16 unit is `!`.
pub fn is_command(text text: List(Int)) -> Bool {
  case text {
    [0x21, ..] -> True
    _ -> False
  }
}

/// The command a `!` line holds, or why it holds none.
pub fn parse(text text: List(Int)) -> Result(Command, Refusal) {
  case words(units: text, word: [], found: []) {
    [command, ..arguments] if command == summon_word ->
      case arguments {
        [creature] -> summon(creature:, level: None)
        [creature, level] ->
          case decimal(units: creature), decimal(units: level) {
            Ok(number), Ok(level) ->
              Ok(Summon(creature2_id: Creature2Id(number), level: Some(level)))
            Ok(_), Error(Nil) -> Error(SummonLevelIsNotAWholeNumber)
            Error(Nil), _ -> Error(SummonTakesACreature2Id)
          }
        [] | [_, _, _, ..] -> Error(SummonTakesACreature2Id)
      }
    [command, ..arguments] if command == level_word ->
      case arguments {
        [level] ->
          decimal(units: level)
          |> result.map(RaiseToLevel)
          |> result.replace_error(LevelTakesAWholeNumber)
        [] | [_, _, ..] -> Error(LevelTakesAWholeNumber)
      }
    [command, ..arguments] if command == experience_word ->
      case arguments {
        [experience] ->
          decimal(units: experience)
          |> result.map(RaiseToExperience)
          |> result.replace_error(ExperienceTakesAWholeNumber)
        [] | [_, _, ..] -> Error(ExperienceTakesAWholeNumber)
      }
    [command, ..arguments] if command == currency_word ->
      case arguments {
        [word, ..account_arguments] if word == account_word ->
          account_currency(arguments: account_arguments)
        [currency_type, amount] ->
          case decimal(units: currency_type), decimal(units: amount) {
            Ok(currency_type), Ok(amount) ->
              Ok(SetCurrency(
                currency_type_id: CurrencyTypeId(currency_type),
                amount:,
              ))
            Error(Nil), _ | _, Error(Nil) ->
              Error(CurrencyTakesATypeAndAnAmount)
          }
        [] | [_] | [_, _, _, ..] -> Error(CurrencyTakesATypeAndAnAmount)
      }
    [command, ..arguments] if command == go_word ->
      case arguments {
        [location] ->
          decimal(units: location)
          |> result.map(fn(id) {
            Go(destination: Named(world_location2_id: id))
          })
          |> result.replace_error(GoTakesAPlace)
        [world_id, world_zone_id, x, y, z] ->
          case
            decimal(units: world_id),
            decimal(units: world_zone_id),
            signed_decimal(units: x),
            signed_decimal(units: y),
            signed_decimal(units: z)
          {
            Ok(world_id), Ok(world_zone_id), Ok(x), Ok(y), Ok(z) ->
              Ok(
                Go(destination: Coordinates(
                  world_id:,
                  world_zone_id:,
                  x:,
                  y:,
                  z:,
                )),
              )
            _, _, _, _, _ -> Error(GoTakesAPlace)
          }
        [] | [_, _] | [_, _, _] | [_, _, _, _] | [_, _, _, _, _, ..] ->
          Error(GoTakesAPlace)
      }
    [command, ..arguments] if command == item_word ->
      case arguments {
        [item] -> item_of(item:, count: Ok(1))
        [item, count] -> item_of(item:, count: decimal(units: count))
        [] | [_, _, _, ..] -> Error(ItemTakesAnItem2IdAndACount)
      }
    [command, ..arguments] if command == quest_word ->
      case arguments {
        [quest, done] if done == done_word ->
          decimal(units: quest)
          |> result.map(fn(number) {
            CompleteQuest(quest2_id: Quest2Id(number))
          })
          |> result.replace_error(QuestTakesAQuest2IdAndDone)
        [] | [_] | [_, _] | [_, _, _, ..] -> Error(QuestTakesAQuest2IdAndDone)
      }
    [command, ..arguments] if command == settle_word ->
      case arguments {
        [] -> Ok(Settle)
        [_, ..] -> Error(SettleTakesNoWords)
      }
    [command, ..arguments] if command == pathxp_word ->
      case arguments {
        [amount] ->
          decimal(units: amount)
          |> result.map(PathExperience)
          |> result.replace_error(PathExperienceTakesAWholeNumber)
        [] | [_, _, ..] -> Error(PathExperienceTakesAWholeNumber)
      }
    [command, revoke, ..arguments]
      if command == title_word && revoke == revoke_word
    ->
      case arguments {
        [id] ->
          decimal(units: id)
          |> result.map(RevokeTitle)
          |> result.replace_error(TitleRevokeTakesAWholeNumber)
        [] | [_, _, ..] -> Error(TitleRevokeTakesAWholeNumber)
      }
    [command, ..arguments] if command == title_word ->
      case arguments {
        [id] ->
          decimal(units: id)
          |> result.map(Title)
          |> result.replace_error(TitleTakesAWholeNumber)
        [] | [_, _, ..] -> Error(TitleTakesAWholeNumber)
      }
    [command, ..arguments] if command == account_item_word ->
      case arguments {
        [id] ->
          decimal(units: id)
          |> result.map(fn(number) {
            AddAccountItem(account_item_id: AccountItemId(number))
          })
          |> result.replace_error(AccountItemTakesAWholeNumber)
        [] | [_, _, ..] -> Error(AccountItemTakesAWholeNumber)
      }
    [_, ..] | [] -> Error(UnknownCommand)
  }
}

/// The command the tables allow, or the refusal that names what they do not
/// hold: a level outside 1 to the highest level, an experience above the
/// highest level's minXpForLevel, an item with no Item2 row, a proxy item and a
/// count of 0, compared as whole numbers so a number of any length is a
/// refusal; for a `!go`, a World, WorldZone or WorldLocation2 with no row, and a
/// position outside the box, in that order; for a `!quest`, a quest with no
/// Quest2 row; and for a `!currency`, a currency type with no row or an amount
/// above the column's limit or the type's cap.
pub fn checked(
  command command: Command,
  tables tables: table_store.Tables,
) -> Result(Command, Refusal) {
  case command {
    Summon(..) -> Ok(command)
    RaiseToLevel(level:) -> {
      let assert Ok(highest) = level.highest_level(tables)
        as "the load requires GameFormula row 145"
      case level >= 1 && level <= highest {
        True -> Ok(command)
        False -> Error(LevelOutOfRange(level:, highest:))
      }
    }
    GiveItem(item2_id:, count:) ->
      case item2.get(tables:, id: item2_id) {
        Error(Nil) -> Error(ItemHasNoRow(item2_id:))
        Ok(row) ->
          case item_property.is_proxy(row), count {
            True, _ -> Error(ItemIsAProxy(item2_id:))
            False, 0 -> Error(ItemCountIsZero)
            False, _ -> Ok(command)
          }
      }
    RaiseToExperience(experience:) -> {
      let assert Ok(highest_level) = level.highest_level(tables)
        as "the load requires GameFormula row 145"
      let assert Ok(top) =
        xp_per_level.get(tables:, id: XpPerLevelId(highest_level))
        as "the load requires the XpPerLevel row of the highest level"
      case experience <= top.min_xp_for_level {
        True -> Ok(command)
        False ->
          Error(ExperienceOutOfRange(experience:, highest: top.min_xp_for_level))
      }
    }
    SetCurrency(currency_type_id:, amount:) ->
      checked_currency(command:, currency_type_id:, amount:, tables:)
    SetAccountCurrency(account_currency_type_id:, ..) ->
      case account_currency_type.get(tables:, id: account_currency_type_id) {
        Ok(_) -> Ok(command)
        Error(Nil) ->
          Error(AccountCurrencyTypeIsNotKept(
            account_currency_type_id: account_currency_type_id.value,
            kept: list.map(account_currency_type.all(tables), fn(row) { row.id }),
          ))
      }
    Go(destination:) ->
      go_refusal(destination:, tables:) |> result.replace(command)
    CompleteQuest(quest2_id:) ->
      case quest2.get(tables:, id: quest2_id) {
        Ok(_) -> Ok(command)
        Error(Nil) -> Error(NoQuest2Row(quest2_id:))
      }
    Settle -> Ok(command)
    PathExperience(..) -> Ok(command)
    Title(..) | RevokeTitle(..) -> Ok(command)
    AddAccountItem(account_item_id:) ->
      case account_item.get(tables:, id: account_item_id) {
        Ok(_) -> Ok(command)
        Error(Nil) -> Error(NoAccountItemRow(account_item_id:))
      }
  }
}

/// The `!currency` command when the type has a CurrencyType row and the amount is within
/// the column's limit and the type's cap; the column is tested first, so a number of any
/// length is refused for it.
fn checked_currency(
  command command: Command,
  currency_type_id currency_type_id: CurrencyTypeId,
  amount amount: Int,
  tables tables: table_store.Tables,
) -> Result(Command, Refusal) {
  let CurrencyTypeId(number) = currency_type_id
  use _ <- result.try(
    currency_type.get(tables:, id: currency_type_id)
    |> result.replace_error(CurrencyTypeIsNotKept(currency_type_id: number)),
  )
  use <- bool.guard(
    when: amount > column_limit,
    return: Error(CurrencyAmountAboveColumn(amount:, highest: column_limit)),
  )
  let cap = currency.cap(tables:, currency_type_id: number)
  use <- bool.guard(
    when: amount > cap,
    return: Error(CurrencyAmountAboveCap(
      currency_type_id: number,
      amount:,
      cap:,
    )),
  )
  Ok(command)
}

/// The place `destination` names for a player facing `facing`: the position as
/// given with that facing for coordinates, the row's own facing for a named place.
/// A destination `checked` allowed always has a place; the refusal is the one
/// `checked` gives for what the place lacks.
pub fn place_of(
  destination destination: Destination,
  facing facing: start_place.Facing,
  tables tables: table_store.Tables,
) -> Result(start_place.Place, Refusal) {
  case destination {
    Coordinates(world_id:, world_zone_id:, x:, y:, z:) ->
      start_place.place(
        world_id:,
        world_zone_id:,
        x: int.to_float(x),
        y: int.to_float(y),
        z: int.to_float(z),
        facing:,
      )
      |> result.replace_error(WorldHasNoRow(world_id:))
    Named(world_location2_id:) -> {
      use row <- result.try(named_row(world_location2_id:, tables:))
      start_place.of_row(row:)
      |> result.replace_error(WorldHasNoRow(world_id: row.world_id))
    }
  }
}

/// The first refusal of a `!go` destination, or `Ok` when the tables allow it.
fn go_refusal(
  destination destination: Destination,
  tables tables: table_store.Tables,
) -> Result(Nil, Refusal) {
  case destination {
    Coordinates(world_id:, world_zone_id:, x:, y:, z:) ->
      check_place(
        tables:,
        world_id:,
        world_zone_id:,
        x: held_near_the_box(AxisX, x),
        y: held_near_the_box(AxisY, y),
        z: held_near_the_box(AxisZ, z),
      )
      |> result.map_error(
        go_refusal_of(_, fn(axis, _) {
          case axis {
            AxisX -> x
            AxisY -> y
            AxisZ -> z
          }
        }),
      )
    Named(world_location2_id:) -> {
      use row <- result.try(named_row(world_location2_id:, tables:))
      check_place(
        tables:,
        world_id: row.world_id,
        world_zone_id: row.world_zone_id,
        x: row.position0,
        y: row.position1,
        z: row.position2,
      )
      |> result.map_error(
        go_refusal_of(_, fn(_, coordinate) { float.truncate(coordinate) }),
      )
    }
  }
}

/// The `!go` refusal for what `check_place` refused; `whole` gives the whole number
/// `!go` names for the coordinate beyond the box, from its axis and its float.
fn go_refusal_of(
  refusal refusal: PlaceRefusal,
  whole whole: fn(Axis, Float) -> Int,
) -> Refusal {
  case refusal {
    NoWorldRow(world_id:) -> WorldHasNoRow(world_id:)
    NoWorldZoneRow(world_zone_id:) -> WorldZoneHasNoRow(world_zone_id:)
    BeyondTheBox(axis:, coordinate:) ->
      PositionOutsideTheBox(axis:, coordinate: whole(axis, coordinate))
  }
}

/// The whole number as a float, held within one past the axis's limit: a number of
/// 309 digits or more has no float, and any number past the limit is outside the box
/// alike.
fn held_near_the_box(axis axis: Axis, whole whole: Int) -> Float {
  let past = axis_limit(axis:).1 + 1
  int.to_float(int.clamp(whole, min: -past, max: past))
}

/// Why the client's tables and box do not hold a place.
pub type PlaceRefusal {
  /// No World row has the id.
  NoWorldRow(world_id: Int)
  /// No WorldZone row has the id.
  NoWorldZoneRow(world_zone_id: Int)
  /// The coordinate on `axis` is outside the box.
  BeyondTheBox(axis: Axis, coordinate: Float)
}

/// `Ok` when the client's tables hold the place and the box takes its position,
/// else the first refusal: the World row, then the WorldZone row, then the first of
/// x, y and z outside the box. `!go` and the sitting bot's `--place` both call it.
pub fn check_place(
  tables tables: table_store.Tables,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Result(Nil, PlaceRefusal) {
  use _ <- result.try(
    world.get(tables:, id: WorldId(world_id))
    |> result.replace_error(NoWorldRow(world_id:)),
  )
  use _ <- result.try(
    world_zone.get(tables:, id: WorldZoneId(world_zone_id))
    |> result.replace_error(NoWorldZoneRow(world_zone_id:)),
  )
  let outside = fn(position: #(Axis, Float)) {
    let limit = int.to_float(axis_limit(axis: position.0).1)
    position.1 <. -1.0 *. limit || position.1 >. limit
  }
  [#(AxisX, x), #(AxisY, y), #(AxisZ, z)]
  |> list.find(outside)
  |> result.map(fn(position) {
    Error(BeyondTheBox(axis: position.0, coordinate: position.1))
  })
  |> result.unwrap(Ok(Nil))
}

/// The name of the axis and the most its coordinate may be either way in the box.
pub fn axis_limit(axis axis: Axis) -> #(String, Int) {
  case axis {
    AxisX -> #("x", x_limit)
    AxisY -> #("y", y_limit)
    AxisZ -> #("z", z_limit)
  }
}

/// The WorldLocation2 row of a named place, or the refusal that it has none.
fn named_row(
  world_location2_id world_location2_id: Int,
  tables tables: table_store.Tables,
) -> Result(world_location2.WorldLocation2, Refusal) {
  world_location2.get(tables:, id: WorldLocation2Id(world_location2_id))
  |> result.replace_error(WorldLocation2HasNoRow(world_location2_id:))
}

/// The box a position is clamped to by the client (`0x1405b5070`): x and z to
/// 32768 either way, y to 2048.
const x_limit = 32_768

const z_limit = 32_768

const y_limit = 2048

/// The summon of the creature the units spell, at the level when there is one.
fn summon(
  creature creature: List(Int),
  level level: Option(Int),
) -> Result(Command, Refusal) {
  decimal(units: creature)
  |> result.map(fn(number) { Summon(creature2_id: Creature2Id(number), level:) })
  |> result.replace_error(SummonTakesACreature2Id)
}

/// The item of the units' Item2 id and the count, when both are whole numbers.
fn item_of(
  item item: List(Int),
  count count: Result(Int, Nil),
) -> Result(Command, Refusal) {
  case decimal(units: item), count {
    Ok(number), Ok(count) -> Ok(GiveItem(item2_id: Item2Id(number), count:))
    Error(Nil), _ | _, Error(Nil) -> Error(ItemTakesAnItem2IdAndACount)
  }
}

/// `!summon` as the UTF-16 units the client sends.
const summon_word = [0x21, 0x73, 0x75, 0x6D, 0x6D, 0x6F, 0x6E]

/// `!level` as the UTF-16 units the client sends.
const level_word = [0x21, 0x6C, 0x65, 0x76, 0x65, 0x6C]

/// `!xp` as the UTF-16 units the client sends.
const experience_word = [0x21, 0x78, 0x70]

/// `!currency` as the UTF-16 units the client sends.
const currency_word = [0x21, 0x63, 0x75, 0x72, 0x72, 0x65, 0x6E, 0x63, 0x79]

/// `account` as the UTF-16 units the client sends: the word after `!currency` that
/// makes the command the account's.
const account_word = [0x61, 0x63, 0x63, 0x6F, 0x75, 0x6E, 0x74]

/// The most the character_currency and the account_currency amount columns hold: a
/// bigint, 2^63 - 1, which is also what the 64-bit total of the 0x0967 message holds.
const column_limit = 9_223_372_036_854_775_807

/// `!go` as the UTF-16 units the client sends.
const go_word = [0x21, 0x67, 0x6F]

/// `!account-item` as the UTF-16 units the client sends.
const account_item_word = [
  0x21, 0x61, 0x63, 0x63, 0x6F, 0x75, 0x6E, 0x74, 0x2D, 0x69, 0x74, 0x65, 0x6D,
]

/// `!item` as the UTF-16 units the client sends.
const item_word = [0x21, 0x69, 0x74, 0x65, 0x6D]

/// `!quest` as the UTF-16 units the client sends.
const quest_word = [0x21, 0x71, 0x75, 0x65, 0x73, 0x74]

/// `!settle` as the UTF-16 units the client sends.
const settle_word = [0x21, 0x73, 0x65, 0x74, 0x74, 0x6C, 0x65]

/// `!pathxp` as the UTF-16 units the client sends.
const pathxp_word = [0x21, 0x70, 0x61, 0x74, 0x68, 0x78, 0x70]

/// `!title` as the UTF-16 units the client sends.
const title_word = [0x21, 0x74, 0x69, 0x74, 0x6C, 0x65]

/// `revoke` as the UTF-16 units the client sends.
const revoke_word = [0x72, 0x65, 0x76, 0x6F, 0x6B, 0x65]

/// `done` as the UTF-16 units the client sends.
const done_word = [0x64, 0x6F, 0x6E, 0x65]

/// The `!currency account` command its arguments after the word `account` make: an
/// account currency type and a total, each one whole decimal number, the total within the
/// column. Whether the type has a row is `checked`'s.
fn account_currency(
  arguments arguments: List(List(Int)),
) -> Result(Command, Refusal) {
  case arguments {
    [account_currency_type, total] ->
      case decimal(units: account_currency_type), decimal(units: total) {
        Ok(account_currency_type), Ok(total) -> {
          use <- bool.guard(
            when: total > column_limit,
            return: Error(AccountCurrencyTotalAboveColumn(
              total:,
              highest: column_limit,
            )),
          )
          Ok(SetAccountCurrency(
            account_currency_type_id: AccountCurrencyTypeId(
              account_currency_type,
            ),
            total:,
          ))
        }
        Error(Nil), _ | _, Error(Nil) ->
          Error(AccountCurrencyTakesATypeAndATotal)
      }
    [] | [_] | [_, _, _, ..] -> Error(AccountCurrencyTakesATypeAndATotal)
  }
}

/// The words of the units, split at spaces (0x20), in order: a run of spaces is
/// one split, and spaces at either end hold no word.
fn words(
  units units: List(Int),
  word word: List(Int),
  found found: List(List(Int)),
) -> List(List(Int)) {
  case units, word {
    [], [] -> list.reverse(found)
    [], [_, ..] -> list.reverse([list.reverse(word), ..found])
    [0x20, ..rest], [] -> words(units: rest, word: [], found:)
    [0x20, ..rest], [_, ..] ->
      words(units: rest, word: [], found: [list.reverse(word), ..found])
    [unit, ..rest], _ -> words(units: rest, word: [unit, ..word], found:)
  }
}

/// The whole number the units spell in decimal: ASCII digits only, at least
/// one, so no sign, fraction, prefix or other script's digit.
fn decimal(units units: List(Int)) -> Result(Int, Nil) {
  case units {
    [] -> Error(Nil)
    [_, ..] ->
      list.try_fold(units, 0, fn(number, unit) {
        case unit >= 0x30 && unit <= 0x39 {
          True -> Ok(number * 10 + unit - 0x30)
          False -> Error(Nil)
        }
      })
  }
}

/// The whole number the units spell, with one optional leading `-` before its
/// digits (`decimal`): `-` alone and `--1` are no number.
fn signed_decimal(units units: List(Int)) -> Result(Int, Nil) {
  case units {
    [0x2D, ..digits] -> decimal(units: digits) |> result.map(int.negate)
    [_, ..] | [] -> decimal(units:)
  }
}

/// The ids, in order, as runs of consecutive numbers: `1 to 9 and 11 to 18`. A run of one
/// is its number.
fn ranges(ids ids: List(Int)) -> String {
  list.fold(ids, [], fn(runs, id) {
    case runs {
      [#(first, last), ..earlier] if id == last + 1 -> [#(first, id), ..earlier]
      _ -> [#(id, id), ..runs]
    }
  })
  |> list.reverse
  |> list.map(fn(run) {
    case run.0 == run.1 {
      True -> int.to_string(run.0)
      False -> int.to_string(run.0) <> " to " <> int.to_string(run.1)
    }
  })
  |> string.join(" and ")
}

/// The text of the system line that answers a refused command.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    UnknownCommand -> "unknown command"
    AccountItemTakesAWholeNumber ->
      "!account-item takes one whole number, an AccountItem id, as !account-item 180"
    NoAccountItemRow(account_item_id:) ->
      "!account-item "
      <> int.to_string(account_item_id.value)
      <> " names no AccountItem row"
    SummonTakesACreature2Id ->
      "!summon takes a Creature2 id and an optional level, as !summon 75048 or !summon 75048 3"
    SummonLevelIsNotAWholeNumber ->
      "!summon's level is a whole number, as !summon 75048 3"
    LevelTakesAWholeNumber ->
      "!level takes one whole number, a level, as !level 10"
    ExperienceTakesAWholeNumber ->
      "!xp takes one whole number, a total experience, as !xp 2860"
    LevelOutOfRange(level:, highest:) ->
      "!level "
      <> int.to_string(level)
      <> " is outside the levels 1 to "
      <> int.to_string(highest)
    ExperienceOutOfRange(experience:, highest:) ->
      "!xp "
      <> int.to_string(experience)
      <> " is above the experience of the highest level, "
      <> int.to_string(highest)
    CurrencyTakesATypeAndAnAmount ->
      "!currency takes a currency type and an amount, as !currency 1 5000"
    CurrencyTypeIsNotKept(currency_type_id:) ->
      "!currency "
      <> int.to_string(currency_type_id)
      <> " is no currency type the client keeps (1 to 7 and 9 to 14)"
    CurrencyAmountAboveCap(currency_type_id:, amount:, cap:) ->
      "!currency "
      <> int.to_string(currency_type_id)
      <> " "
      <> int.to_string(amount)
      <> " is above the most that currency holds, "
      <> int.to_string(cap)
    CurrencyAmountAboveColumn(amount:, highest:) ->
      "!currency amount "
      <> int.to_string(amount)
      <> " is above the most a total can hold, "
      <> int.to_string(highest)
    GoTakesAPlace ->
      "!go takes a World id, a WorldZone id and x y z, as !go 22 1189 -5438 -966 -1093, or a WorldLocation2 id, as !go 8300"
    WorldHasNoRow(world_id:) ->
      "!go: World "
      <> int.to_string(world_id)
      <> " is not in the client's tables"
    WorldZoneHasNoRow(world_zone_id:) ->
      "!go: WorldZone "
      <> int.to_string(world_zone_id)
      <> " is not in the client's tables"
    WorldLocation2HasNoRow(world_location2_id:) ->
      "!go: WorldLocation2 "
      <> int.to_string(world_location2_id)
      <> " is not in the client's tables"
    PositionOutsideTheBox(axis:, coordinate:) -> {
      let #(name, limit) = axis_limit(axis:)
      "!go: "
      <> name
      <> " "
      <> int.to_string(coordinate)
      <> " is outside "
      <> int.to_string(-limit)
      <> " to "
      <> int.to_string(limit)
    }
    ItemTakesAnItem2IdAndACount ->
      "!item takes an Item2 id and an optional count, as !item 90021 or !item 90021 3"
    ItemHasNoRow(item2_id:) ->
      "!item "
      <> int.to_string(item2_id.value)
      <> " is no row of the Item2 table"
    ItemIsAProxy(item2_id:) ->
      "!item does not give a proxy item ("
      <> int.to_string(item2_id.value)
      <> "): the client reads its stack limit and its deletable flag from another item, and the server reads the item's own row"
    ItemCountIsZero -> "!item's count is at least 1"
    QuestTakesAQuest2IdAndDone ->
      "!quest takes a Quest2 id and the word done, as !quest 5972 done"
    NoQuest2Row(quest2_id: Quest2Id(value:)) ->
      "!quest " <> int.to_string(value) <> " names no Quest2 row"
    SettleTakesNoWords -> "!settle takes no words after it"
    PathExperienceTakesAWholeNumber ->
      "!pathxp takes one whole number, an experience to add, as !pathxp 270"
    TitleTakesAWholeNumber ->
      "!title takes one whole number, a CharacterTitle id, as !title 12"
    TitleRevokeTakesAWholeNumber ->
      "!title revoke takes one whole number, a CharacterTitle id, as !title revoke 12"
    AccountCurrencyTakesATypeAndATotal ->
      "!currency account takes an account currency type and a total, as !currency account 9 60"
    AccountCurrencyTypeIsNotKept(account_currency_type_id:, kept:) ->
      "!currency account "
      <> int.to_string(account_currency_type_id)
      <> " is no account currency type the client keeps ("
      <> ranges(ids: kept)
      <> ")"
    AccountCurrencyTotalAboveColumn(total:, highest:) ->
      "!currency account total "
      <> int.to_string(total)
      <> " is above the most a total can hold, "
      <> int.to_string(highest)
  }
}

/// What the commands leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Development commands",
      missing: "`!item` of a proxy item, whose stack limit and deletable flag the client reads from another item",
    ),
    gap.Entry(
      area: "Development commands",
      missing: "`!settle`, which saves a residence on the Skyplot property for the sender with no quest step and no broker: it stands in for the route a quest and the broker give a character a residence by, which is missing",
    ),
  ]
}
