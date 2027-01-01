-- The dust devils of Malgrave (Creature2 36581, "Tanglewind Dust Devil") throw the player who
-- steps into them, by the rule the Jumpshrooms use (genesis_prime/unit/movement/step_on).
-- The throw is Spell4 39913, which the client's polling spell of the unit starts (Spell4
-- 39911, effect 88101), and one of its rows counts a ride of quest 7652 (Spell4Effects 90480).
--
-- The sphere, 3 m round the unit's foot, is bezgelor's design: the client's polling spell
-- reaches 7 m.
insert into content.step_on_spell (creature_id, spell4_id, height, radius, source)
values
  (36581, 39913, 0.0, 3.0, 'bezgelor');
