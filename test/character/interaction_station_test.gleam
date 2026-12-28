//// A click on a crafting station: the request 0x7EA {unit, 44} (`interaction.take`), the one
//// window the character holds (`character.State.window`) and what the character does with
//// the rule's result. Expected values come from these places.
//// - `0x140479560.station_kind`: the client marks a unit with kind 44 only when Creature2
////   `tradeSkillIdStation` (word 0x44 of the record) is not 0, the player's level is at least 10
////   and an active tradeskill matches (`0x1403a0e80`: the Tradeskill row's flags hold bit 4 or
////   8, and the station is -1 or the tradeskill's own id).
//// - `0x14039d880`: the click opens the client's crafting window inside the call, so the
////   server writes nothing and holds the window.
//// - `0x140c48150` entry 44: the kind is not offered on a dead unit or a Hostile one, and its
////   reach is 6.0 between the two bodies' edges, plus the 3.0 the request may add
////   (`opcode.0x7ea`).
//// - `0x1403e85d0.interaction_check`: any 0x7ea ends the interaction held before it, and the
////   client's own end is {0, 0x65}.
//// - The rows (the fixture): Creature2 56722 (Weapons Crafting Station, station 1,
////   Weaponsmith), 56724 (station 12, Armorer), 6999 (Cooking Workbench, station 2) and 21793
////   (station -1, any), all of faction 219, which is Friendly to both player factions. The
////   Tradeskill rows 1, 2, 12 and 21 have flags 4, 9, 4 and 4; 13 has flags 2, so it is
////   no crafting profession.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/interaction.{EngravingStation, Opens, Station}
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/link/message as link_message
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/facts_support
import support/trainer_support as trainers
import support/vendor_support
import tools/owned_test
import unit/cast/cast_support

/// Creature2 56722: Weapons Crafting Station, station 1.
const weapons_station = 56_722

/// Creature2 56724: station 12.
const armor_station = 56_724

/// Creature2 6999: Cooking Workbench, station 2.
const cooking_station = 6999

/// Creature2 21793: station -1, a station of any tradeskill.
const any_station = 21_793

/// The kind the client sends for a station (`0x140479560.station_kind`).
const station_kind = 44

/// Creature2 49962: Runecrafting Station, whose activationFlags hold bit 0x400000.
const engraving_station = 49_962

/// The kind the client sends for an engraving station (`0x140479560.engraving_kind`).
const engraving_kind = 79

/// The edge gap a request is answered up to: 6.0 for kind 44 plus the 3.0 a request may add.
const reach = 9.0

/// The unit Adjutant Trixion, a trainer, is in the pictures that hold one.
const trainer_unit = 42

/// What the rule says of a request of kind 44 on the creature, `gap` from the player's edge,
/// for a player of the faction and level with these active tradeskills.
fn click(
  creature_id creature_id: Int,
  gap gap: Float,
  level level: Int,
  tradeskills tradeskills: List(Int),
) -> interaction.Taken {
  trainers.taken_with(
    player: trainers.player(faction: Exile, level:),
    picture: trainers.picture(creature_id:, gap:, alive: True),
    unit_id: trainers.unit,
    kind: station_kind,
    tradeskills:,
    logged: set.new(),
  )
}

/// Asserts the request is taken: the window is held on the unit, and the server writes nothing.
fn assert_held(taken taken: interaction.Taken, why why: String) -> Nil {
  assert taken.effects == [] as { why <> ": the client opens its own window" }
  assert taken.window == Opens(opened: Station(unit_id: trainers.unit))
    as { why <> ": the window is held on the unit" }
  assert taken.logged == set.new() as { why <> ": nothing is logged" }
}

pub fn a_click_on_a_station_holds_the_window_only_for_a_player_the_client_would_let_click_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(weapons_station, [1], "the Weaponsmith station and Weaponsmithing"),
      #(armor_station, [12], "the Armorer station and Armorer"),
      #(cooking_station, [2], "the Cooking station and Cooking (flags 9)"),
      #(
        weapons_station,
        [13, 1],
        "a matching profession among others is enough",
      ),
      #(any_station, [21], "a station of -1 and any crafting tradeskill"),
    ],
    fn(row) {
      let #(creature_id, tradeskills, why) = row
      assert_held(click(creature_id:, gap: 1.0, level: 10, tradeskills:), why:)
    },
  )
  assert_held(
    click(creature_id: weapons_station, gap: 1.0, level: 50, tradeskills: [1]),
    why: "level 50 holds: the boundary is 10",
  )
  assert_held(
    click(
      creature_id: weapons_station,
      gap: reach -. 0.1,
      level: 10,
      tradeskills: [1],
    ),
    why: "a gap just inside 9.0 holds",
  )
  // Each of these is a click the client would not send.
  trainers.assert_declined(
    click(creature_id: weapons_station, gap: 1.0, level: 9, tradeskills: [1]),
    ["level"],
    why: "level 9",
  )
  trainers.assert_declined(
    click(creature_id: weapons_station, gap: 1.0, level: 10, tradeskills: []),
    ["tradeskill"],
    why: "no tradeskill",
  )
  trainers.assert_declined(
    click(creature_id: weapons_station, gap: 1.0, level: 10, tradeskills: [12]),
    ["tradeskill"],
    why: "a tradeskill that is not the station's",
  )
  trainers.assert_declined(
    trainers.taken_holding(
      player: trainers.player(faction: Exile, level: 10),
      picture: trainers.picture(
        creature_id: weapons_station,
        gap: 1.0,
        alive: True,
      ),
      unit_id: trainers.unit,
      kind: station_kind,
      held: [
        store.HeldTradeskill(tradeskill_id: 1, experience: 0, active: False),
      ],
      logged: set.new(),
    ),
    ["tradeskill"],
    why: "Weaponsmithing held but not active",
  )
  trainers.assert_declined(
    click(creature_id: any_station, gap: 1.0, level: 10, tradeskills: [13]),
    ["tradeskill"],
    why: "a station of -1 and a tradeskill whose flags hold neither bit 4 nor bit 8",
  )
  trainers.assert_declined(
    click(
      creature_id: weapons_station,
      gap: reach +. 0.1,
      level: 10,
      tradeskills: [1],
    ),
    ["too far"],
    why: "out of reach",
  )
  trainers.assert_declined(
    click(creature_id: trainers.thorpe, gap: 1.0, level: 10, tradeskills: [1]),
    ["station"],
    why: "word 0x44 is 0 on a trainer",
  )
  let picture =
    trainers.picture(creature_id: weapons_station, gap: 1.0, alive: True)
  trainers.assert_declined(
    trainers.taken_with(
      player: trainers.player(faction: Exile, level: 10),
      picture:,
      unit_id: 99,
      kind: station_kind,
      tradeskills: [1],
      logged: set.new(),
    ),
    ["not shown"],
    why: "a unit that is not shown",
  )
}

pub fn a_hostile_or_dead_station_click_is_refused_as_the_client_refuses_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = fn(picture) {
    trainers.taken_with(
      player: trainers.player(faction: Dominion, level: 10),
      picture:,
      unit_id: trainers.unit,
      kind: station_kind,
      tradeskills: [1],
      logged: set.new(),
    )
  }
  assert_held(
    held(trainers.picture(creature_id: weapons_station, gap: 1.0, alive: True)),
    why: "the control: the Friendly live station holds",
  )
  trainers.assert_declined(
    held(trainers.picture(creature_id: weapons_station, gap: 1.0, alive: False)),
    ["dead"],
    why: "a dead station",
  )
  let assert Ok(shown.ShownCreature(..) as unit) =
    dict.get(
      trainers.picture(creature_id: weapons_station, gap: 1.0, alive: True),
      trainers.unit,
    )
    as "the picture holds the station"
  let hostile =
    dict.insert(
      trainers.picture(creature_id: weapons_station, gap: 1.0, alive: True),
      trainers.unit,
      shown.ShownCreature(
        ..unit,
        hostile_to: Hostile(exile: True, dominion: True),
      ),
    )
  trainers.assert_declined(held(hostile), ["Hostile"], why: "a Hostile station")
}

/// A Dominion character of level 10 who holds Weaponsmithing, and the picture: the Weapons
/// Crafting Station as unit 40, Dorian Walker (a vendor) as unit 41 and Adjutant Trixion (a
/// trainer) as unit 42, all in reach.
fn a_player_at_the_station() -> #(State, Rules, shown.Picture) {
  let #(entered, rules) = driver.a_medic_at(level: 10)
  let trixion =
    trainers.picture(creature_id: trainers.trixion, gap: 1.0, alive: True)
  let assert Ok(trainer) = dict.get(trixion, trainers.unit)
    as "the picture holds the trainer"
  let picture =
    dict.insert(
      trainers.picture_with_the_vendor(creature_id: weapons_station, gap: 1.0),
      trainer_unit,
      trainer,
    )
  #(
    character.State(..entered.character, tradeskills: [
      store.HeldTradeskill(tradeskill_id: 1, experience: 0, active: True),
    ]),
    trainers.rules_with_the_vendor(rules:),
    picture,
  )
}

/// The refusal outs of a buy of the first item of a vendor's window, and the reasons logged
/// after it, for a character that holds this window.
fn buy_with(
  state state: State,
  rules rules: Rules,
  window window: option.Option(interaction.OpenWindow),
) -> #(List(character_out.Out), set.Set(String)) {
  let assert Ok(body) =
    vendor_purchase_message.encode(vendor_purchase_message.VendorPurchase(
      unique_id: 2,
      quantity: 1,
    ))
    as "two 32-bit values fit the message"
  let assert Ok(buy) =
    intent.for_character(message_id: vendor_purchase_message.message_id, body:)
    as "the body is one the client's reader accepts"
  let #(after, outs) =
    character_rule.step(
      state: character.State(..state, window:),
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: buy,
        facts: facts_support.at(
          picture: vendor_support.picture_with_walker(gap: 1.0),
          now_ms: 0,
        ),
      ),
    )
  #(outs, after.logged)
}

/// The ids of the frames a forwarded message is settled with, in order.
fn settled_ids(outs outs: List(character_out.Out)) -> List(Int) {
  list.flat_map(outs, fn(out) {
    case out {
      character_out.ToLink(link_message.Settled(frames:, ..)) ->
        cast_support.ids(frames:)
      _ -> []
    }
  })
}

pub fn one_window_is_held_at_a_time_and_a_vendor_or_trainer_action_against_another_window_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, picture) = a_player_at_the_station()
  let vendor_open =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  assert interaction.vendor_of(window: vendor_open.window) != None
    as "a vendor click holds the vendor's window"
  let trainer_open =
    trainers.clicked_state(
      state: vendor_open,
      rules:,
      unit_id: trainer_unit,
      kind: trainers.kind,
      picture:,
    )
  assert interaction.trainer_of(window: trainer_open.window) != None
    as "a trainer click replaces it with the trainer's window"
  assert interaction.vendor_of(window: trainer_open.window) == None
    as "and the vendor's is gone"
  let station_open =
    trainers.clicked_state(
      state: trainer_open,
      rules:,
      unit_id: trainers.unit,
      kind: station_kind,
      picture:,
    )
  assert station_open.window == Some(Station(unit_id: trainers.unit))
    as "a station click replaces the trainer's window with the station's"
  let vendor_again =
    trainers.clicked_state(
      state: station_open,
      rules:,
      unit_id: trainers.vendor_unit,
      kind: 0x31,
      picture:,
    )
  assert interaction.vendor_of(window: vendor_again.window) != None
    as "a vendor click replaces the station's window"
  assert interaction.trainer_of(window: vendor_again.window) == None
    as "and no trainer window is held beside it"
  // A buy needs the vendor's window: against the trainer's or the station's it is refused
  // as it is with no window (`opcode.0xbe`).
  let none = buy_with(state:, rules:, window: None)
  assert settled_ids(outs: none.0) == [0x106]
    as "a buy with no window is refused with the 0x106"
  assert buy_with(state:, rules:, window: trainer_open.window) == none
    as "a buy against the trainer's window is refused the same way"
  assert buy_with(state:, rules:, window: station_open.window) == none
    as "a buy against the station's window is refused the same way"
}

fn holds_a_station(
  window window: option.Option(interaction.OpenWindow),
) -> Bool {
  case window {
    Some(Station(..)) -> True
    _ -> False
  }
}

pub fn any_0x7ea_but_a_station_click_ends_the_station_window_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, picture) = a_player_at_the_station()
  let opened =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind: station_kind,
      picture:,
    )
  assert opened.window == Some(Station(unit_id: trainers.unit))
    as "a station click the rule takes holds the window"
  list.each(
    [
      #(0, 0x65, "the client's own end {0, 0x65} (its OnClose)"),
      #(trainers.vendor_unit, 0x31, "a vendor click"),
      #(trainer_unit, trainers.kind, "a trainer click"),
      #(trainers.unit, 37, "a talk to the station"),
      #(trainers.unit, 0x3f, "a click of a kind the rule does not take"),
    ],
    fn(row) {
      let #(unit_id, kind, what) = row
      let after =
        trainers.clicked_state(state: opened, rules:, unit_id:, kind:, picture:)
      assert !holds_a_station(window: after.window)
        as { what <> " ends the station window" }
    },
  )
  let kept =
    character_rule.step(
      state: opened,
      rules:,
      now: world_entry_support.now(),
      message: trainers.forwarded_responses_shown(picture:),
    )
  assert { kept.0 }.window == opened.window
    as "the dialog's responses shown (0x0356) is no new interaction: the window is kept"
}

/// What the rule says of a request of kind 79 on the unit of the picture, for a player of level 1
/// with no tradeskill: the client's chooser tests neither (`0x140479560.engraving_kind`).
fn engraving_click(
  picture picture: shown.Picture,
  unit_id unit_id: Int,
) -> interaction.Taken {
  trainers.taken(
    player: trainers.player(faction: Exile, level: 1),
    picture:,
    unit_id:,
    kind: engraving_kind,
    logged: set.new(),
  )
}

pub fn a_click_on_an_engraving_station_opens_the_engraving_window_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(
        trainers.picture(creature_id: engraving_station, gap: 1.0, alive: True),
        "a station that is a creature",
      ),
      #(
        trainers.object_picture(creature_id: engraving_station, gap: 1.0),
        "a station that is a static object",
      ),
      #(
        trainers.picture(
          creature_id: engraving_station,
          gap: reach -. 0.1,
          alive: True,
        ),
        "a gap just inside 9.0",
      ),
    ],
    fn(row) {
      let taken = engraving_click(picture: row.0, unit_id: trainers.unit)
      assert taken.effects == []
        as { row.1 <> ": the client opens its own window" }
      assert taken.window
        == Opens(opened: EngravingStation(unit_id: trainers.unit))
        as { row.1 <> ": the engraving window is held on the unit" }
      assert taken.logged == set.new() as { row.1 <> ": nothing is logged" }
    },
  )
}

pub fn an_engraving_click_is_refused_for_a_unit_the_client_would_not_send_test() -> Nil {
  use <- owned_test.run(10_000)
  let station = fn(gap, alive) {
    trainers.picture(creature_id: engraving_station, gap:, alive:)
  }
  list.each(
    [
      #(
        trainers.picture(creature_id: weapons_station, gap: 1.0, alive: True),
        trainers.unit,
        "0x400000",
        "a unit without the flag",
      ),
      #(station(reach +. 0.5, True), trainers.unit, "too far", "out of reach"),
      #(station(1.0, False), trainers.unit, "dead", "a dead unit"),
      #(
        trainers.picture_hostile(
          creature_id: engraving_station,
          gap: 1.0,
          alive: True,
          hostile: Hostile(exile: True, dominion: True),
        ),
        trainers.unit,
        "Hostile",
        "a Hostile unit",
      ),
      #(station(1.0, True), 77, "not shown", "a unit that is not shown"),
    ],
    fn(row) {
      let #(picture, unit_id, word, why) = row
      trainers.assert_declined(
        engraving_click(picture:, unit_id:),
        [word],
        why:,
      )
    },
  )
}
