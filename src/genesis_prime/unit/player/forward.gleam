//// The unit's hop of a client intent the character decides (genesis_prime/unit/message
//// `Client`): the unit reads the facts the character's rule needs at the moment it takes the
//// intent, and forwards the intent with them.
////
//// ```
//// Client(seq, intent) ─▶ forwarded ─▶ #(unit, [ToCharacter(Forwarded(seq, intent, facts))])
//// ```
////
//// - **The facts are the ones at the take**, not those of a later news: the character judges the
////   intent against the unit as it was when the client sent it (`unit_state.facts_of`).
//// - **A prop's report carries the unit's own facts alone:** its rule reads no other unit, and the
////   client sends one for each of up to 1,000 props, so a picture in each would grow the load of a
////   plot with the square of its props.

import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state

/// The unit, unchanged, and the one message for the character: the intent with the facts the unit
/// reads now.
pub fn forwarded(
  entered entered: unit_state.State,
  now now: Now,
  seq seq: Int,
  intent intent: intent_character.Intent,
) -> #(unit_state.State, List(Out)) {
  #(entered, [
    out.ToCharacter(
      message: character_message.Forwarded(
        seq:,
        intent:,
        facts: case reads_own_facts_alone(intent:) {
          True -> unit_state.own_facts_of(entered:)
          False -> unit_state.facts_of(entered:, now:)
        },
      ),
    ),
  ])
}

/// Whether the intent's rule reads no other unit, for one the client sends by itself for each
/// prop.
fn reads_own_facts_alone(intent intent: intent_character.Intent) -> Bool {
  case intent {
    intent_character.Decor(asked:) ->
      case asked {
        housing_decor_asked.HousingDecorPropReport(..) -> True
        housing_decor_asked.HousingDecorUpdate(..)
        | housing_decor_asked.HousingDecorItemUse(..)
        | housing_decor_asked.HousingEditMode(..)
        | housing_decor_asked.HousingDecorCrateAll(..) -> False
      }
    intent_character.Chat(..)
    | intent_character.ActionSetSaved(..)
    | intent_character.ActionSetSwitched(..)
    | intent_character.AmpReset(..)
    | intent_character.Interaction(..)
    | intent_character.Quest(..)
    | intent_character.QuestTurnedIn(..)
    | intent_character.Inventory(..)
    | intent_character.SatchelMove(..)
    | intent_character.Purchase(..)
    | intent_character.LootTake(..)
    | intent_character.LootVacuum
    | intent_character.BuyBack(..)
    | intent_character.Sale(..)
    | intent_character.TradeskillLearn(..)
    | intent_character.Talent(..)
    | intent_character.GridCraft(..)
    | intent_character.Info(..)
    | intent_character.Who(..)
    | intent_character.Friendship(..)
    | intent_character.Group(..)
    | intent_character.Channel(..)
    | intent_character.GuildRegister(..)
    | intent_character.GuildOperation(..)
    | intent_character.GuildInviteResponse(..)
    | intent_character.Trade(..)
    | intent_character.Market(..)
    | intent_character.Auction(..)
    | intent_character.FriendWindow(..)
    | intent_character.ItemStore(..)
    | intent_character.HousingPlug(..)
    | intent_character.Repair(..)
    | intent_character.RuneSlots(..)
    | intent_character.Conversion(..)
    | intent_character.HousingVisit(..)
    | intent_character.Instance(..)
    | intent_character.Finder(..)
    | intent_character.Mail(..)
    | intent_character.Report(..)
    | intent_character.Keys(..)
    | intent_character.DailyLogin
    | intent_character.RewardTrackClaim(..)
    | intent_character.TitleShowRequest(..)
    | intent_character.GenericUnlock(..)
    | intent_character.ChallengeChoice(..)
    | intent_character.ItemSalvage(..)
    | intent_character.PathUnlock(..)
    | intent_character.PathChange(..)
    | intent_character.PathPlace(..)
    | intent_character.AccountItemTake(..)
    | intent_character.RewardRotationAsked(..)
    | intent_character.Roll(..)
    | intent_character.FlightPurchase(..)
    | intent_character.ChairSit(..)
    | intent_character.Emote(..) -> False
  }
}
