//// What a player's strike does to a harvest node (genesis_prime/shared/creature/harvest_node):
//// it takes health and nothing else. Its states and stack are dropped and it rolls no critical
//// hit; the node's defence already stops nothing. The blow that breaks the node leaves it away
//// until its corpse timer, which runs for the time drawn for this life, and owes its breaker
//// `Gathered`. The creature process carries the result out (genesis_prime/unit/creature/creature).

import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/map/message as map_message
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Tell as StrikeTell, Answered,
}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/unit/creature/creature_life.{type Body, type Life}
import gleam/option.{type Option, None, Some}

/// A node after a strike: its life, the answer to the striker, the news for its viewers and,
/// when the strike broke it, the time it stays away and what its breaker is told.
pub type Struck {
  Struck(
    life: Life,
    answer: Answered,
    news: List(creature_life.News),
    broke: Option(#(Int, map_message.Payload)),
  )
}

/// A strike of a player on the node of `creature_id` at `level`, whose gated rows were checked
/// already: `gates_passed` holds those the node passed.
pub fn struck(
  life life: Life,
  body body: Body,
  tell tell: StrikeTell,
  gates_passed gates_passed: List(Int),
  creature_id creature_id: Creature2Id,
  level level: Int,
) -> Struck {
  let reaction =
    creature_life.struck(
      life:,
      body:,
      strike: strike_tell.Strike(
        ..tell,
        offence: hit.Offence(..tell.offence, crit_chance: 0.0),
        controls: [],
        stack: None,
      ),
    )
  let answer =
    Answered(..reaction.answer, outcome: case reaction.answer.outcome {
      strike_tell.Landed(..) as landed ->
        strike_tell.Landed(..landed, gates_passed:)
      strike_tell.Immune(..)
      | strike_tell.Deflected(..)
      | strike_tell.Refused(..) -> reaction.answer.outcome
    })
  // A strike whose rows all failed their gates changes nothing to show.
  let news = case
    creature_life.health(life: reaction.life) == creature_life.health(life:)
  {
    True -> []
    False -> reaction.news
  }
  case reaction.corpse_for_ms, creature_life.despawned(life:, body:) {
    Some(_), Some(#(away, away_for_ms)) ->
      Struck(
        life: away,
        answer:,
        news:,
        broke: Some(#(
          away_for_ms,
          map_message.Gathered(gathered: harvest_node.Gathered(
            creature_id:,
            level:,
            max_health: body.max_health,
          )),
        )),
      )
    Some(_), None | None, _ ->
      Struck(life: reaction.life, answer:, news:, broke: None)
  }
}
