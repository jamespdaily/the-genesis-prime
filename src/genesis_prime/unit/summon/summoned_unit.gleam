//// A player unit's side of its summons: each bot that is out, its step
//// (genesis_prime/unit/summon/bot_step), its orders (genesis_prime/unit/summon/pet_order)
//// and its timer, what the pet bars' presses name and what the owner's client is told of a
//// pet. The summon rule (genesis_prime/shared/spell/summon) says which are out.
////
//// ```
//// Made(summon) ─▶ added ─▶ 0x262 (type 24), 0x16c, 0x68
//// Gone(summon) ─▶ removed ─▶ 0x16c, 0x77f, 0x355
//// ```
////
//// The client adds a pet by 0x68 alone and only when its unit exists, and takes one from its
//// pets by 0x77f alone (`opcode.0x68`, `0x1403b6de0.pets`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/pet_added.{PetAdded}
import genesis_prime/data/message/pet_removed.{PetRemoved}
import genesis_prime/data/message/pet_stance_changed.{PetStanceChanged}
import genesis_prime/data/table/action_bar_shortcut_set
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Spell4Id, ActionBarShortcutSetId, Spell4Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/summon.{type Key, type Summon}
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{type Pet, Pet}
import genesis_prime/unit/sight/shown
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/pet_order
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// One bot that is out: its summon, the pet it was made as, whose level and health it keeps,
/// its step, the slot its timer is kept in, its orders and whether its next step first stops
/// it where it is.
pub type Running {
  Running(
    summon: Summon,
    pet: Pet,
    bot: bot_step.Bot,
    slot: Int,
    orders: pet_order.Orders,
    halt: Bool,
  )
}

/// What a button of a pet bar does.
pub type Button {
  AttackButton
  StopButton
  DismissAllButton
  DismissButton
  GoToButton(spell4_id: Spell4Id)
}

/// The bots that are out, how many casts the unit's bots have made, which the next cast id
/// is made from, and whether the server placed the owner since the bots last stepped.
pub opaque type State {
  State(bots: List(Running), casts: Int, jumped: Bool)
}

/// The timer of the bot in slot 0; the slot 1's is the next id. The numbers are none of the
/// connection's (genesis_prime/connection/state), since the test driver runs both processes'
/// timers side by side.
const first_timer = 50

/// The stances a pet may take: the client's five bits (`GameLib.CodeEnumPetStance`). That a
/// bot takes each of them, and that a new one is in Assist, is after bezgelor.
const valid_stances = 0x1f

/// The bar of the pet's commands, PrimaryPetBar, and the set put on it
/// (`ActionSetLib.CodeEnumShortcutSet`, `ActionBarShortcutSet.pet_bars`).
const command_bar = 1

const command_set = 299

/// The bar of the bot in slot 0, PetMiniBar0, the slot 1's being the next, and the set
/// that holds one pet's own dismiss, whose 0x16c value is that pet's unit id.
const first_pet_bar = 2

const pet_set = 499

/// The types of a shortcut set's slot that the pet bars hold: a spell, a command of one pet
/// and a command of all pets (`ActionBarShortcutSet.pet_bars`).
const spell_shortcut = 6

const own_pet_shortcut = 11

const pets_shortcut = 12

/// No bot.
pub fn new() -> State {
  State(bots: [], casts: 0, jumped: False)
}

/// The bots that are out, in the order they were made.
pub fn bots(state state: State) -> List(Running) {
  state.bots
}

/// The state with the bot of `summon`, made as `pet`, which stands at the pet's place.
pub fn added(state state: State, summon summon: Summon, pet pet: Pet) -> State {
  let slot = case list.any(state.bots, fn(one) { one.slot == 0 }) {
    False -> 0
    True -> 1
  }
  let running =
    Running(
      summon:,
      pet:,
      bot: bot_step.new(place: pet.place),
      slot:,
      orders: pet_order.new(),
      halt: False,
    )
  State(..state, bots: list.append(state.bots, [running]))
}

/// The state without the bot of the summon `key`.
pub fn removed(state state: State, key key: Key) -> State {
  State(
    ..state,
    bots: list.filter(state.bots, fn(one) { one.summon.key != key }),
  )
}

/// The bot of the unit `unit_id`, when one is out.
pub fn bot(state state: State, unit_id unit_id: Int) -> Result(Running, Nil) {
  list.find(state.bots, fn(one) { one.summon.unit_id == unit_id })
}

/// The timer of a bot.
pub fn timer(running running: Running) -> TimerId {
  TimerId(first_timer + running.slot)
}

/// Whether the timer is one a bot waits on.
pub fn owns(timer timer: TimerId) -> Bool {
  timer == TimerId(first_timer) || timer == TimerId(first_timer + 1)
}

/// The state with what this bot's step left of it: its path and attack, and its orders,
/// the stop it was to make taken.
pub fn stepped(
  state state: State,
  running running: Running,
  bot bot: bot_step.Bot,
  orders orders: pet_order.Orders,
) -> State {
  State(
    ..state,
    bots: list.map(state.bots, fn(one) {
      case one.summon.key == running.summon.key {
        True -> Running(..one, bot:, orders:, halt: False)
        False -> one
      }
    }),
  )
}

/// The id the next cast of a bot of the unit `owner` takes.
pub fn next_cast_id(state state: State, owner owner: Int) -> Int {
  unit_id_range.bot_cast_id(owner:, count: state.casts)
}

/// The state once a bot's cast took the next id.
pub fn cast_taken(state state: State) -> State {
  State(..state, casts: state.casts + 1)
}

/// The server placed the owner: each bot is placed beside them at its next step.
pub fn jumped(state state: State) -> State {
  State(..state, jumped: state.bots != [])
}

/// Whether the owner was placed since the last step, and the state that has taken it.
pub fn jump_taken(state state: State) -> #(State, Bool) {
  #(State(..state, jumped: False), state.jumped)
}

/// Why the create of a bot's unit cannot be made from its creature's rows.
pub type PetError {
  NoCreatureRow
  NoHealthAtLevel
  NoDisplay
}

/// The row a bot's create lacks, for its log line.
pub fn pet_error_text(error error: PetError) -> String {
  case error {
    NoCreatureRow -> "Creature2 holds no row of it"
    NoHealthAtLevel -> "it has no health at this level"
    NoDisplay -> "its display group holds no display"
  }
}

/// The bot of `summon` as its create needs it, at `place`, at its owner's level: its
/// creature's own health at that level and the first display of its creature's group. It
/// takes its owner's faction, a guess.
pub fn pet_of(
  tables tables: table_store.Tables,
  summon summon: Summon,
  owner_unit_id owner_unit_id: Int,
  level level: Int,
  faction_id faction_id: Int,
  place place: Place,
) -> Result(Pet, PetError) {
  let creature_id = summon.bot.creature_id
  use row <- result.try(
    creature2.get(tables, creature_id)
    |> result.replace_error(NoCreatureRow),
  )
  use health <- result.try(
    spawn.health_at(tables:, row:, level:)
    |> result.replace_error(NoHealthAtLevel),
  )
  use display_info_id <- result.map(
    spawn.group_display(tables:, group: row.creature2_display_group_id)
    |> result.replace_error(NoDisplay),
  )
  Pet(
    owner_unit_id:,
    creature_id:,
    health:,
    level:,
    display_info_id:,
    faction_id:,
    place:,
  )
}

/// The button of the set the server puts on the bar, in this slot.
pub fn button(
  tables tables: table_store.Tables,
  bar bar: Int,
  slot slot: Int,
) -> Result(Button, Nil) {
  use set_id <- result.try(case bar {
    _ if bar == command_bar -> Ok(command_set)
    2 | 3 -> Ok(pet_set)
    _ -> Error(Nil)
  })
  use row <- result.try(action_bar_shortcut_set.get(
    tables:,
    id: ActionBarShortcutSetId(set_id),
  ))
  use held <- result.try(
    list.drop(
      [
        #(row.shortcut_type00, row.object_id00),
        #(row.shortcut_type01, row.object_id01),
        #(row.shortcut_type02, row.object_id02),
        #(row.shortcut_type03, row.object_id03),
        #(row.shortcut_type04, row.object_id04),
        #(row.shortcut_type05, row.object_id05),
        #(row.shortcut_type06, row.object_id06),
        #(row.shortcut_type07, row.object_id07),
        #(row.shortcut_type08, row.object_id08),
        #(row.shortcut_type09, row.object_id09),
        #(row.shortcut_type10, row.object_id10),
        #(row.shortcut_type11, row.object_id11),
      ],
      slot,
    )
    |> list.first,
  )
  case held {
    #(kind, 0) if kind == pets_shortcut -> Ok(AttackButton)
    #(kind, 1) if kind == pets_shortcut -> Ok(StopButton)
    #(kind, 2) if kind == pets_shortcut -> Ok(DismissAllButton)
    #(kind, 2) if kind == own_pet_shortcut -> Ok(DismissButton)
    #(kind, spell) if kind == spell_shortcut -> Ok(GoToButton(Spell4Id(spell)))
    _ -> Error(Nil)
  }
}

/// The spells the command bar's buttons place, whose plans are built with the other
/// shortcut spells' (genesis_prime/unit/spell/shortcut_spell).
pub fn placed_spells(tables tables: table_store.Tables) -> List(Int) {
  list.filter_map([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11], fn(slot) {
    case button(tables:, bar: command_bar, slot:) {
      Ok(GoToButton(spell4_id:)) -> Ok(spell4_id.value)
      Ok(AttackButton)
      | Ok(StopButton)
      | Ok(DismissAllButton)
      | Ok(DismissButton)
      | Error(Nil) -> Error(Nil)
    }
  })
}

/// The button of the command bar in this slot, shown only while a bot is out.
fn shown_command(
  state state: State,
  tables tables: table_store.Tables,
  bar bar: Int,
  slot slot: Int,
) -> Result(Button, Nil) {
  use <- bool.guard(
    when: bar != command_bar || state.bots == [],
    return: Error(Nil),
  )
  button(tables:, bar:, slot:)
}

/// The command of a press of a pet command button (0x73).
pub fn command(
  state state: State,
  tables tables: table_store.Tables,
  bar bar: Int,
  slot slot: Int,
) -> Result(Button, Nil) {
  case shown_command(state:, tables:, bar:, slot:) {
    Ok(AttackButton as found)
    | Ok(StopButton as found)
    | Ok(DismissAllButton as found) -> Ok(found)
    Ok(DismissButton) | Ok(GoToButton(..)) | Error(Nil) -> Error(Nil)
  }
}

/// The bot a press of its own button dismisses (0x68a).
pub fn own_dismiss(
  state state: State,
  tables tables: table_store.Tables,
  bar bar: Int,
  slot slot: Int,
) -> Result(Int, Nil) {
  use running <- result.try(
    list.find(state.bots, fn(one) { pet_bar(one) == bar }),
  )
  case button(tables:, bar:, slot:) {
    Ok(DismissButton) -> Ok(running.summon.unit_id)
    Ok(AttackButton)
    | Ok(StopButton)
    | Ok(DismissAllButton)
    | Ok(GoToButton(..))
    | Error(Nil) -> Error(Nil)
  }
}

/// The spell of a press of a button that places it on the ground (0x96).
pub fn go_to_spell(
  state state: State,
  tables tables: table_store.Tables,
  bar bar: Int,
  slot slot: Int,
) -> Result(Spell4Id, Nil) {
  case shown_command(state:, tables:, bar:, slot:) {
    Ok(GoToButton(spell4_id:)) -> Ok(spell4_id)
    Ok(AttackButton)
    | Ok(StopButton)
    | Ok(DismissAllButton)
    | Ok(DismissButton)
    | Error(Nil) -> Error(Nil)
  }
}

/// The action bar of one bot's own dismiss.
fn pet_bar(running: Running) -> Int {
  first_pet_bar + running.slot
}

/// Every creature the owner may attack (`shown.foe`), each as a bot reads it: whether it
/// holds the owner on its threat list, by the life it is in, and whether it has struck the
/// owner.
pub fn foes(
  picture picture: shown.Picture,
  faction faction: PlayerFaction,
  owner_unit_id owner_unit_id: Int,
  fighters fighters: List(#(Int, Int)),
  strikers strikers: Set(Int),
  now_ms now_ms: Int,
) -> List(pet_order.Foe) {
  shown.every_foe(picture:, faction:, caster_unit_id: owner_unit_id)
  |> list.map(read(_, fighters:, strikers:, now_ms:))
}

/// Of the units `unit_ids`, those the owner may attack, each read as by `foes`.
pub fn named_foes(
  picture picture: shown.Picture,
  unit_ids unit_ids: List(Int),
  faction faction: PlayerFaction,
  owner_unit_id owner_unit_id: Int,
  fighters fighters: List(#(Int, Int)),
  strikers strikers: Set(Int),
  now_ms now_ms: Int,
) -> List(pet_order.Foe) {
  list.unique(unit_ids)
  |> list.filter_map(shown.foe(
    picture:,
    unit_id: _,
    faction:,
    caster_unit_id: owner_unit_id,
  ))
  |> list.map(read(_, fighters:, strikers:, now_ms:))
}

/// The creatures the bots' next step reads, which gives each bot the pick that `foes` would:
/// every one the owner may attack while a bot may take one that nothing names
/// (`pet_order.takes_any_foe`), else of the owner's fighters (its strikers are among them),
/// its held target and the creature of each Attack order those it may attack.
pub fn sighted(
  state state: State,
  picture picture: shown.Picture,
  held held: Option(Int),
  owner owner: Place,
  faction faction: PlayerFaction,
  owner_unit_id owner_unit_id: Int,
  fighters fighters: List(#(Int, Int)),
  strikers strikers: Set(Int),
  now_ms now_ms: Int,
) -> List(pet_order.Foe) {
  let any =
    list.any(state.bots, fn(one) {
      pet_order.takes_any_foe(
        orders: one.orders,
        bot: one.bot,
        halt: one.halt,
        owner:,
        now_ms:,
      )
    })
  case any {
    True ->
      foes(picture:, faction:, owner_unit_id:, fighters:, strikers:, now_ms:)
    False -> {
      let ordered =
        list.filter_map(state.bots, fn(one) {
          case one.orders.attack {
            Some(pet_order.Ordered(unit_id:, ..)) -> Ok(unit_id)
            None -> Error(Nil)
          }
        })
      named_foes(
        picture:,
        unit_ids: list.flatten([
          list.map(fighters, fn(fighter) { fighter.0 }),
          option.values([held]),
          ordered,
        ]),
        faction:,
        owner_unit_id:,
        fighters:,
        strikers:,
        now_ms:,
      )
    }
  }
}

/// A creature the owner may attack, as a bot reads it at `now_ms`.
fn read(
  found found: shown.FoeCreature,
  fighters fighters: List(#(Int, Int)),
  strikers strikers: Set(Int),
  now_ms now_ms: Int,
) -> pet_order.Foe {
  let shown.FoeCreature(unit_id:, life:, path:, hit_radius:) = found
  pet_order.Foe(
    target: bot_step.Target(
      unit_id:,
      life:,
      place: creature_path.place_at(path:, now_ms:),
      hit_radius:,
    ),
    fighting: list.contains(fighters, #(unit_id, life)),
    struck: set.contains(strikers, unit_id),
  )
}

/// Each bot's orders after the event.
fn ordered(state: State, change: fn(Running) -> Running) -> State {
  State(..state, bots: list.map(state.bots, change))
}

fn told(running: Running, event: pet_order.Event) -> Running {
  Running(
    ..running,
    orders: pet_order.after(orders: running.orders, event:),
    halt: running.halt || pet_order.halts(event:),
  )
}

/// The owner pressed Attack with `held` as its target: each bot is ordered at it when it is
/// a creature the owner may attack.
pub fn attack_pressed(
  state state: State,
  held held: Option(Int),
  foes foes: List(pet_order.Foe),
) -> State {
  case list.find(foes, fn(foe) { held == Some(foe.target.unit_id) }) {
    Ok(foe) -> {
      let target = pet_order.Ordered(foe.target.unit_id, foe.target.life)
      ordered(state, told(_, pet_order.AttackPressed(target:)))
    }
    Error(Nil) -> state
  }
}

/// The owner pressed Stop at `owner` with `held` as its target: each bot stops and returns.
pub fn stop_pressed(
  state state: State,
  held held: Option(Int),
  owner owner: Place,
) -> State {
  ordered(state, told(_, pet_order.StopPressed(held:, owner:)))
}

/// The owner placed Go To at `point`, which faces as the owner does.
pub fn go_to(state state: State, point point: Place) -> State {
  let spots = pet_order.go_to_places(point:, count: list.length(state.bots))
  State(
    ..state,
    bots: list.map2(state.bots, spots, fn(running, spot) {
      told(running, pet_order.GoToPressed(spot:))
    }),
  )
}

/// The stances a pick may name.
const stances = [
  pet_order.Assist,
  pet_order.Stay,
  pet_order.Passive,
  pet_order.Defensive,
  pet_order.Aggressive,
]

/// The bit of a stance (`GameLib.CodeEnumPetStance`).
fn bits_of(stance: pet_order.Stance) -> Int {
  case stance {
    pet_order.Assist -> 0x01
    pet_order.Stay -> 0x02
    pet_order.Passive -> 0x04
    pet_order.Defensive -> 0x08
    pet_order.Aggressive -> 0x10
  }
}

/// The 0x68F that tells the client the stance of one bot.
fn stance_frame(running: Running) -> Frame {
  let body =
    bit_stream.must(
      PetStanceChanged(
        unit_id: running.summon.unit_id,
        stance: bits_of(running.orders.stance),
      ),
      pet_stance_changed.encode,
    )
  Frame(message_id: pet_stance_changed.message_id, body:)
}

/// The owner picked a stance for the pet `unit_id`, or for all of them for 0: the state,
/// the 0x68F of each bot it names and why nothing changed, when nothing did. The client
/// has changed its own text already, so a refused pick is answered with the stance each
/// named bot holds.
pub fn stance_picked(
  state state: State,
  unit_id unit_id: Int,
  bits bits: Int,
  now_ms now_ms: Int,
) -> #(State, List(Frame), Option(String)) {
  let named = fn(one: Running) { unit_id == 0 || one.summon.unit_id == unit_id }
  let #(state, why) = case
    list.any(state.bots, named),
    list.find(stances, fn(stance) { bits_of(stance) == bits })
  {
    False, _ -> #(state, Some("no bot of the unit is out"))
    True, Error(Nil) -> #(state, Some("it is not one stance's bit"))
    True, Ok(stance) -> #(
      ordered(state, fn(running) {
        case named(running) {
          False -> running
          True -> {
            let here = bot_step.place(bot: running.bot, now_ms:)
            told(running, pet_order.StancePicked(stance:, here:))
          }
        }
      }),
      None,
    )
  }
  let frames = list.filter(state.bots, named) |> list.map(stance_frame)
  #(state, frames, why)
}

/// What the owner's client is told when a bot appears, `state` holding it already: the
/// unit, the command bar if it is the only bot, its own bar and then the pet, the order a
/// retail server's packets hold, as bezgelor records it.
pub fn made_frames(
  state state: State,
  summon summon: Summon,
  pet pet: Pet,
  server_time_ms server_time_ms: Int,
) -> List(Frame) {
  let unit_id = summon.unit_id
  let command = case state.bots {
    [_] -> [
      unit_frame.action_bar_frame(
        bar: command_bar,
        shortcut_set_id: command_set,
        value: unit_id,
      ),
    ]
    _ -> []
  }
  // `state` holds the bot (`added`), so it has its bar and its stance.
  let own = case bot(state:, unit_id:) {
    Ok(running) -> {
      let added =
        bit_stream.must(
          PetAdded(
            unit_id:,
            spell4_id: summon.spell4_id.value,
            valid_stances:,
            stance: bits_of(running.orders.stance),
          ),
          pet_added.encode,
        )
      [
        unit_frame.action_bar_frame(
          bar: pet_bar(running),
          shortcut_set_id: pet_set,
          value: unit_id,
        ),
        Frame(message_id: pet_added.message_id, body: added),
      ]
    }
    Error(Nil) -> []
  }
  list.flatten([
    [pet_unit.create_frame(unit_id:, pet:, server_time_ms:)],
    command,
    own,
  ])
}

/// What the owner's client is told when a bot goes, `state` still holding it: its bar is
/// cleared, the pet goes, the command bar goes with the last bot and then the unit.
pub fn gone_frames(state state: State, summon summon: Summon) -> List(Frame) {
  let cleared = fn(bar) {
    unit_frame.action_bar_frame(bar:, shortcut_set_id: 0, value: 0)
  }
  let removed =
    bit_stream.must(PetRemoved(unit_id: summon.unit_id), pet_removed.encode)
  let own = case bot(state:, unit_id: summon.unit_id) {
    Ok(running) -> [cleared(pet_bar(running))]
    Error(Nil) -> []
  }
  let command = case state.bots {
    [_] -> [cleared(command_bar)]
    _ -> []
  }
  list.flatten([
    own,
    [Frame(message_id: pet_removed.message_id, body: removed)],
    command,
    [unit_frame.unit_removed_frame(unit_id: summon.unit_id)],
  ])
}
