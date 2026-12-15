-- A quest row that is not active (state other than 1 and 2) holds NULL in the two arrays of the
-- objects its objectives counted, as in every other active-only column of the row. An active row
-- holds both arrays, empty while it has counted nothing.
alter table character_quest
  alter column used_objective drop not null,
  alter column used_objective drop default,
  alter column used_spawn drop not null,
  alter column used_spawn drop default;
