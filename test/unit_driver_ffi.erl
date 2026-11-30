%% What the unit driver (`unit_driver.gleam`) keeps for a test: the unit each connection state of
%% the test stands beside, in an ETS table that the test's own process owns (a test body runs in
%% a process of its own, so nothing is shared between tests, and the table ends with the
%% process). A connection state is a value, and a test may step one state twice, so the unit is
%% kept under the state it was left beside, not under a slot. The table, not the process
%% dictionary, holds the states: a crash report prints the whole dictionary of a process that
%% fails, and a state is large.
-module(unit_driver_ffi).
-export([recall/1, remember/2, replace/2, coerce/1, tagged/2, kept/0, put_back/1]).

table() ->
    case erlang:get(unit_driver_table) of
        undefined ->
            Table = ets:new(unit_driver, [set, private]),
            erlang:put(unit_driver_table, Table),
            Table;
        Table -> Table
    end.

%% The value kept under the key, or `{error, nil}`.
recall(Key) ->
    Table = table(),
    case ets:info(Table, size) of
        0 -> {error, nil};
        _ ->
            case ets:lookup(Table, erlang:phash2(Key)) of
                [] -> {error, nil};
                [{_, Bucket}] ->
                    case lists:keyfind(Key, 1, Bucket) of
                        {Key, Value} -> {ok, Value};
                        false -> {error, nil}
                    end
            end
    end.

%% Keeps the value under the key. `true` when the key was kept before with another value.
remember(Key, Value) ->
    Slot = erlang:phash2(Key),
    Bucket = case ets:lookup(table(), Slot) of [] -> []; [{_, Held}] -> Held end,
    Differs = case lists:keyfind(Key, 1, Bucket) of
        {Key, Value} -> false;
        {Key, _Other} -> true;
        false -> false
    end,
    ets:insert(table(), {Slot, lists:keystore(Key, 1, Bucket, {Key, Value})}),
    Differs.

%% Keeps the value under the key, whatever was kept before: for a step the unit takes alone and
%% for a test that plants a unit.
replace(Key, Value) ->
    Slot = erlang:phash2(Key),
    Bucket = case ets:lookup(table(), Slot) of [] -> []; [{_, Held}] -> Held end,
    ets:insert(table(), {Slot, lists:keystore(Key, 1, Bucket, {Key, Value})}),
    nil.

coerce(Value) -> Value.

%% Whether the value is a tuple whose first element is the atom, or the atom.
tagged(Value, Tag) ->
    Atom = binary_to_atom(Tag, utf8),
    (is_tuple(Value) andalso tuple_size(Value) > 0 andalso element(1, Value) =:= Atom)
        orelse Value =:= Atom.

%% Every unit kept, to be put back by `put_back`.
kept() -> ets:tab2list(table()).

%% Keeps exactly the units `kept` returned.
put_back(Objects) ->
    Table = table(),
    ets:delete_all_objects(Table),
    ets:insert(Table, Objects),
    nil.
