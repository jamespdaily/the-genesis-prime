//// A request to talk to a unit that an open talk goal of its event holds
//// (`genesis_prime/character/interaction`, and the character's rule that tells the map).
//// Expected values come from these places.
//// - `opcode.0x357`: the dialog opens when the server answers with 0x357 alone. A creature
////   with no quest response ends the talk at once, and without 0x357 it stays open.
//// - `opcode.0x7ea` and `opcode.0x357.order`: once the goal is closed the client ignores
////   0x357, so it is sent before the map is told of the talk.
//// - Creature2 68886 (Captain Hugo) is the unit of TargetGroup 12471, which objective 4641
////   of PublicEvent 680 names; its row gives and receives no quest. Creature2 74812 (Dorian
////   Walker) offers one.

import character/world_entry_support
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{ToLink, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction.{OpenDialog, TellTalk}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/table/id.{Creature2Id, RaceId}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/set
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/game_connection_support as connection_support
import support/vendor_support
import tools/owned_test

const unit = 40

const hugo = 68_886

/// The facts of a picture that shows the creature as unit 40 ahead of the player, marked as
/// one an open talk goal holds or not.
fn facts(creature creature: Int, marked marked: Bool) -> unit_facts.Facts {
  let assert Ok(shown.ShownCreature(..) as walker) =
    dict.get(
      vendor_support.picture_with_walker(gap: 2.0),
      vendor_support.walker_unit,
    )
    as "the walker stands in the picture"
  let facts =
    facts_support.at(
      picture: dict.from_list([
        #(
          unit,
          shown.ShownCreature(..walker, creature_id: Creature2Id(creature)),
        ),
      ]),
      now_ms: 1000,
    )
  let assert Ok(unit_facts.Creature(talkable:)) = dict.get(facts.units, unit)
    as "the shown creature is a unit of the facts"
  unit_facts.Facts(
    ..facts,
    units: dict.insert(
      facts.units,
      unit,
      unit_facts.Creature(
        talkable: unit_facts.Talkable(..talkable, event_talk: marked),
      ),
    ),
  )
}

fn request() -> interaction.Asked {
  interaction.RequestAsked(request: InteractionRequest(unit_id: unit, kind: 37))
}

/// What the rule answers a request to talk to unit 40 with, for a player with no quest.
fn taken(
  creature creature: Int,
  marked marked: Bool,
  offer offer: interaction.Offer,
) -> List(interaction.Effect) {
  interaction.take(
    asked: request(),
    player: interaction_player.Player(
      race_id: RaceId(3),
      faction: player_faction.Exile,
      place: connection_support.entry_place(),
      level: 6,
    ),
    facts: facts(creature:, marked:),
    tables: character_tables.shared(),
    sets: creature_set.none(),
    vendors: vendor_support.stocking(creature_ids: []),
    offers: fn(_) { offer },
    talk_targets: fn(_, _) { False },
    tradeskills: [],
    taxi_nodes: [],
    logged: set.new(),
  ).effects
}

pub fn a_talk_an_event_goal_holds_is_answered_before_the_map_is_told_test() -> Nil {
  use <- owned_test.run(60_000)

  assert taken(creature: hugo, marked: True, offer: interaction.NothingToOffer)
    == [OpenDialog(unit_id: unit), TellTalk(unit_id: unit)]
    as "no quest of its own, and the open goal holds it: 0x357, then the tell"
  // A goal that is closed, or none, leaves the unit unmarked: declined as any creature
  // with nothing to offer.
  let assert [interaction.Log(level: LogWarning, text:)] =
    taken(creature: hugo, marked: False, offer: interaction.NothingToOffer)
    as "a talk no goal holds is logged and unanswered"
  assert string.contains(text, "no quest")
  assert taken(creature: 74_812, marked: False, offer: interaction.Offered)
    == [OpenDialog(unit_id: unit)]
    as "a quest giver's dialog is as before"

  let #(player, rules) =
    driver.a_player_in(tables: character_tables.shared(), level: 6, quests: [])
  let #(_, outs) =
    character_rule.step(
      state: player.character,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.Interaction(asked: request()),
        facts: facts(creature: hugo, marked: True),
      ),
    )
  assert outs
    == [
      ToLink(
        link_message.Settled(seq: 1, frames: [
          character_frame.dialog_open_frame(unit_id: unit),
        ]),
      ),
      ToUnit(unit_message.TellMap(
        from: player.character.address,
        told: map_message.TalkedInCopy(
          unit: player.character.unit,
          unit_id: unit,
        ),
      )),
    ]
}
