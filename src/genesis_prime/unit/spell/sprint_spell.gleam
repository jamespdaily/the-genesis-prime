//// The plan of Spell4 80529, the sprint the server casts itself. A stub: it plans the spell on each call
//// and holds no derivation of the tables' load yet.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/spell_plan.{type Spell}

/// The plan, read from the tables.
pub fn spell(tables tables: table_store.Tables) -> Spell {
  case
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: 80_529,
      chain: [],
    )
  {
    Ok(spell) -> spell
    Error(error) -> panic as spell_plan.describe(error:)
  }
}
