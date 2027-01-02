-- The dust devils of Malgrave (Creature2 36581, "Tanglewind Dust Devil") throw the player who
-- steps into them, by the rule the Jumpshrooms use (genesis_prime/unit/movement/step_on).
-- The throw is Spell4 39913, which the client's polling spell of the unit starts (Spell4
-- 39911, effect 88101), and one of its rows counts a ride of quest 7652 (Spell4Effects 90480).
--
-- The reach is the client's: the throw's telegraph is a circle of 5 m round the unit
-- (TelegraphDamage 10838), and its area's constraints end at 5 m (Spell4AoeTargetConstraints
-- 114). The 7 m of the polling spell is how far that spell looks, not where a player is thrown.
insert into content.step_on_spell (creature_id, spell4_id, height, radius, source)
values
  (36581, 39913, 0.0, 5.0, 'client');
