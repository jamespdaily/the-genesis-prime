//// The spell a "use a tool" objective (a type 5 objective, `QuestObjective.type.5`) is linked
//// to. The client has no rule for it, so the link is a server choice.

import genesis_prime/data/table/loader/store as table_store

/// How a spell came to be the link.
pub type Rule {
  ByCastGroup
  ByOnlyName
}

/// The spell an objective is linked to and how.
pub type Link {
  Link(spell4_id: Int, rule: Rule)
}

/// Why an objective has no link.
pub type Why {
  NoSpellNames
  SeveralNameNoneMatches
  SeveralMatch
}

/// The link of the quest's objective with this reward pane, or why it has none.
pub fn link_of(
  tables _tables: table_store.Tables,
  quest_id _quest_id: Int,
  reward_pane _reward_pane: Int,
) -> Result(Link, Why) {
  Error(NoSpellNames)
}

/// The Spell4 ids whose description names the quest, the spells of cast objectives left out.
pub fn naming(
  tables _tables: table_store.Tables,
  quest_id _quest_id: Int,
) -> List(Int) {
  []
}

/// Every spell some objective is linked to, in Spell4 id order.
pub fn linked_spells(tables _tables: table_store.Tables) -> List(Int) {
  []
}
