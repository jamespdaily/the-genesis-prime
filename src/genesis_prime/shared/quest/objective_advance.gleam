//// One row of a spell's QuestAdvanceObjective effect, as the unit hands it to the character:
//// the character's quest log turns it into progress (genesis_prime/character/quest/quest_advance).

/// `amount` added to the progress of the objective at `objective_index` of the quest
/// `quest_id`.
pub type Advance {
  Advance(quest_id: Int, objective_index: Int, amount: Int)
}
