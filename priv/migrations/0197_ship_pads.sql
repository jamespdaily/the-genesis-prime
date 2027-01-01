-- The jump pad of Grimvault's two crashed ships (Creature2 38965, "Jump Pad - Grimvault
-- T1E3 - MLB") throws the player who steps on it, by the rule the Jumpshrooms use
-- (genesis_prime/unit/movement/step_on).
--
-- The row is bezgelor's: that the pad takes Spell4 41115, since the client's names for the two
-- share one tag, the unit has no activate spell and no client row joins them, and the sphere
-- of 4.6 m round the pad, from its model's half width times its scale.
insert into content.step_on_spell (creature_id, spell4_id, height, radius, source)
values
  (38965, 41115, 0.0, 4.6, 'bezgelor');
