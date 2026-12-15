-- A quest row that is not active (state other than 1 and 2) holds NULL in the two arrays of the
-- objects its objectives counted, as it does in every other active-only column of the row. An
-- active row holds both arrays, empty while it has counted nothing. The arrays lose their default,
-- so a row that is made says which form it has.
--
-- The existing rows keep every column; only the two arrays of a row that is not active go from
-- empty to NULL, which loses nothing, since the old check held them empty. The three checks that
-- read the arrays (`character_quest_used_match`, `character_quest_used_objective_in_six`,
-- `character_quest_used_spawn_is_positive`) pass a NULL and stay. The check that held a row that
-- is not active to empty arrays is replaced by one that holds each array present exactly when the
-- row is active.
alter table character_quest
  alter column used_objective drop not null,
  alter column used_objective drop default,
  alter column used_spawn drop not null,
  alter column used_spawn drop default;

alter table character_quest
  drop constraint character_quest_used_only_when_active;

update character_quest
set used_objective = null, used_spawn = null
where state not in (1, 2);

alter table character_quest
  add constraint character_quest_active_has_its_used_objects
    check ((state in (1, 2)) = (used_objective is not null)
      and (state in (1, 2)) = (used_spawn is not null));

comment on column character_quest.used_objective is 'The objective index, 0 to 5, of each object the quest has counted, read with used_spawn entry by entry; empty while an active quest has counted none, NULL while the quest is not active.';
comment on column character_quest.used_spawn is 'The spawn row of each object the quest has counted, read with used_objective entry by entry; empty while an active quest has counted none, NULL while the quest is not active.';
