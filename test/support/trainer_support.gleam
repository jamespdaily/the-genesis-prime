//// A tradeskill trainer in the player's picture, and the click on it, for the tests of the
//// trainer window's rule (`interaction_trainer_test`, `tradeskill_trainer_gate_test`). The
//// expected values are in the tests, each from the client's rows and code.
////
//// - Creature2 19938 (Crafting Trainer Thorpe) and 36167 (Adjutant Trixion) have the trainer
////   column -1 (every tradeskill a trainer may teach); Creature2 31898 (Archie) has 17 (one
////   tradeskill). Thorpe is of faction 171 and Trixion of faction 170. Faction2Relationship
////   686 makes 170 Hostile to an Exile, 685 makes 171 Hostile to a Dominion player, and 770
////   makes 170 Friendly to a Dominion player (`faction_level`, the client's `0x14045a950`),
////   so each test reads the disposition from the tables instead of stating it.
//// - The player's hit radius is 1.2 (Race.hitRadius, every playable race), and the picture
////   gives the trainer a hit radius of 1.0, the gap being worked from it (`0x1403ad690`).

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/data/message/dialog_responses_shown.{DialogResponsesShown}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{
  type Hostile, Attackable, Hostile,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction.{type PlayerFaction}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option
import gleam/set.{type Set}
import gleam/string
import support/character_tables
import support/facts_support
import support/game_connection_support as connection_support
import support/player_state_support
import support/vendor_support

/// The unit the trainer is in a picture.
pub const unit = 40

/// A creature Hostile to no player.
pub const friendly = Hostile(exile: False, dominion: False)

/// Another player's unit in a picture.
pub const another_player = 9

/// Crafting Trainer Thorpe: faction 171, trainer column -1.
pub const thorpe = 19_938

/// Adjutant Trixion: faction 170, trainer column -1.
pub const trixion = 36_167

/// Archie the Architect: faction 171, trainer column 17.
pub const archie = 31_898

/// The hit radius the picture gives the trainer.
pub const radius = 1.0

/// The kind the client sends for a tradeskill trainer (`0x1403a71f0`).
pub const kind = 43

/// The Faction2 of the creature in the tables (the picture carries the one its 0x262 gave).
pub fn faction_of(creature_id creature_id: Int) -> Int {
  let assert Ok(row) =
    creature2.get(character_tables.shared(), Creature2Id(creature_id))
    as "the fixture holds the trainer's row"
  row.faction_id
}

/// Which player factions a unit of `faction_id` is Hostile to, as the tables' relationships give
/// it.
pub fn hostile_to(faction_id faction_id: Int) -> Hostile {
  faction_level.hostile_to_players(
    levels: faction_level.build(tables: character_tables.shared()),
    faction_id:,
  )
}

/// The creature `creature_id` as unit 40 in a picture, `gap` from the player's edge straight
/// ahead of the player at the entry place, alive or dead, with another player as unit 9.
pub fn picture(
  creature_id creature_id: Int,
  gap gap: Float,
  alive alive: Bool,
) -> shown.Picture {
  let faction_id = faction_of(creature_id:)
  dict.from_list([
    #(
      unit,
      shown.ShownCreature(
        spawn_id: SpawnId(1),
        creature_id: Creature2Id(creature_id),
        faction_id:,
        checklist_index: 0,
        path: creature_path.Standing(at: vendor_support.ahead_of_the_player(
          hit_radius: radius,
          gap:,
        )),
        life: 4,
        alive:,
        hit_radius: radius,
        attackable: Attackable(exile: True, dominion: True),
        hostile_to: hostile_to(faction_id:),
        in_combat: False,
        held: [],
        unit_states: [],
        face: option.None,
        faced_yaw: option.None,
        area_pickable: True,
      ),
    ),
    #(another_player, shown.ShownPlayer(state: player_state_support.a_player())),
  ])
}

/// The creature `creature_id` as a static object, unit 40 in a picture, `gap` from the player's
/// edge straight ahead of the player at the entry place, with another player as unit 9.
pub fn object_picture(
  creature_id creature_id: Int,
  gap gap: Float,
) -> shown.Picture {
  let faction_id = faction_of(creature_id:)
  dict.from_list([
    #(
      unit,
      shown.ShownObject(
        spawn_id: SpawnId(1),
        creature_id: Creature2Id(creature_id),
        faction_id:,
        checklist_index: 0,
        place: vendor_support.ahead_of_the_player(hit_radius: radius, gap:),
        hit_radius: radius,
        hostile_to: hostile_to(faction_id:),
      ),
    ),
    #(another_player, shown.ShownPlayer(state: player_state_support.a_player())),
  ])
}

/// `picture` with Dorian Walker (a vendor) as unit 41, in reach.
pub fn picture_with_the_vendor(
  creature_id creature_id: Int,
  gap gap: Float,
) -> shown.Picture {
  let assert Ok(walker) =
    dict.get(vendor_support.picture_with_walker(gap: 1.0), 40)
    as "the vendor picture holds the walker as unit 40"
  dict.insert(picture(creature_id:, gap:, alive: True), vendor_unit, walker)
}

/// The unit Dorian Walker is in `picture_with_the_vendor`.
pub const vendor_unit = 41

/// A player of the faction and level at the entry place, of the Race the faction's tests use.
pub fn player(
  faction faction: PlayerFaction,
  level level: Int,
) -> interaction_player.Player {
  interaction_player.Player(
    race_id: id.RaceId(case faction {
      player_faction.Exile -> 3
      player_faction.Dominion -> 1
    }),
    faction:,
    place: connection_support.entry_place(),
    level:,
  )
}

/// `picture` with the creature hostile as said, whatever its faction.
pub fn picture_hostile(
  creature_id creature_id: Int,
  gap gap: Float,
  alive alive: Bool,
  hostile hostile: Hostile,
) -> shown.Picture {
  let creatures = picture(creature_id:, gap:, alive:)
  let assert Ok(shown.ShownCreature(..) as creature) = dict.get(creatures, unit)
    as "the picture holds the creature"
  dict.insert(
    creatures,
    unit,
    shown.ShownCreature(..creature, hostile_to: hostile),
  )
}

/// What the rule answers a request of `kind` for `unit_id` with, for the player over the
/// picture, with the reasons already logged and no active tradeskill.
pub fn taken(
  player player: interaction_player.Player,
  picture picture: shown.Picture,
  unit_id unit_id: Int,
  kind kind: Int,
  logged logged: Set(String),
) -> interaction.Taken {
  taken_with(player:, picture:, unit_id:, kind:, tradeskills: [], logged:)
}

/// `taken` for a player whose active tradeskills have these ids.
pub fn taken_with(
  player player: interaction_player.Player,
  picture picture: shown.Picture,
  unit_id unit_id: Int,
  kind kind: Int,
  tradeskills tradeskills: List(Int),
  logged logged: Set(String),
) -> interaction.Taken {
  taken_holding(
    player:,
    picture:,
    unit_id:,
    kind:,
    held: list.map(tradeskills, fn(id) {
      store.HeldTradeskill(tradeskill_id: id, experience: 0, active: True)
    }),
    logged:,
  )
}

/// `taken` for a player who holds these tradeskills, active or not.
pub fn taken_holding(
  player player: interaction_player.Player,
  picture picture: shown.Picture,
  unit_id unit_id: Int,
  kind kind: Int,
  held held: List(store.HeldTradeskill),
  logged logged: Set(String),
) -> interaction.Taken {
  taken_over(
    tables: character_tables.shared(),
    player:,
    picture:,
    unit_id:,
    kind:,
    held:,
    taxi_nodes: [],
    logged:,
  )
}

/// `taken` over these tables for a player who holds these flight path nodes.
pub fn taken_over(
  tables tables: table_store.Tables,
  player player: interaction_player.Player,
  picture picture: shown.Picture,
  unit_id unit_id: Int,
  kind kind: Int,
  held held: List(store.HeldTradeskill),
  taxi_nodes taxi_nodes: List(Int),
  logged logged: Set(String),
) -> interaction.Taken {
  interaction.take(
    asked: interaction.RequestAsked(InteractionRequest(unit_id:, kind:)),
    player:,
    facts: facts_support.at(picture:, now_ms: 0),
    tables:,
    sets: creature_set.none(),
    vendors: vendor_support.stocking(creature_ids: [74_812]),
    offers: fn(_) { interaction.NothingToOffer },
    talk_targets: fn(_, _) { False },
    tradeskills: held,
    taxi_nodes:,
    logged:,
  )
}

/// The request as the link hands it to the character, with the facts of the picture.
pub fn forwarded(
  unit_id unit_id: Int,
  kind kind: Int,
  picture picture: shown.Picture,
) -> character_message.Message {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "a unit id and a 7-bit kind fit the message"
  let assert Ok(asked) = intent.for_character(message_id: 0x07EA, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(
    seq: 1,
    intent: asked,
    facts: facts_support.at(picture:, now_ms: 0),
  )
}

/// The client's 0x0356 (the dialog's responses shown) as the link hands it to the character.
pub fn forwarded_responses_shown(
  picture picture: shown.Picture,
) -> character_message.Message {
  let assert Ok(body) = dialog_responses_shown.encode(DialogResponsesShown)
    as "the message has no fields"
  let assert Ok(shown) =
    intent.for_character(message_id: dialog_responses_shown.message_id, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(
    seq: 1,
    intent: shown,
    facts: facts_support.at(picture:, now_ms: 0),
  )
}

/// The rules of the character with Dorian Walker's stock known, so a vendor click opens.
pub fn rules_with_the_vendor(rules rules: Rules) -> Rules {
  character_settings.Rules(
    ..rules,
    quests: character_settings.QuestRules(
      ..rules.quests,
      vendors: vendor_support.stocking(creature_ids: [74_812]),
    ),
  )
}

/// The state and the outs after the character takes the request.
pub fn clicked(
  state state: State,
  rules rules: Rules,
  unit_id unit_id: Int,
  kind kind: Int,
  picture picture: shown.Picture,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: forwarded(unit_id:, kind:, picture:),
  )
}

/// The state after the character takes the request (`clicked`).
pub fn clicked_state(
  state state: State,
  rules rules: Rules,
  unit_id unit_id: Int,
  kind kind: Int,
  picture picture: shown.Picture,
) -> State {
  clicked(state:, rules:, unit_id:, kind:, picture:).0
}

/// Asserts the request is declined: one warning that holds each of the words, and no window.
pub fn assert_declined(
  taken taken: interaction.Taken,
  words words: List(String),
  why why: String,
) -> Nil {
  let assert [interaction.Log(level: LogWarning, text:)] = taken.effects
    as { why <> ": a declined request is one warning the first time" }
  list.each(words, fn(word) {
    assert string.contains(text, word)
      as { why <> ": the warning names " <> word }
  })
  assert taken.window == interaction.Closes as { why <> ": nothing is held" }
}
