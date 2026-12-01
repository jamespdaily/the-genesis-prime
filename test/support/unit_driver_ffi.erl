%% What the unit driver (`unit_driver.gleam`) keeps for a test: the unit each connection state of
%% the test stands beside, in an ETS table that the test's own process owns (a test body runs in
%% a process of its own, so nothing is shared between tests, and the table ends with the
%% process). A connection state is a value, and a test may step one state twice, so the unit is
%% kept under the state it was left beside, not under a slot. The table, not the process
%% dictionary, holds the states: a crash report prints the whole dictionary of a process that
%% fails, and a state is large. The test's settings (the rules, the join) are in the dictionary,
%% each in a fun (`setting/1`).
-module(unit_driver_ffi).
-export([recall/1, remember/2, replace/2, coerce/1, tagged/2, kept/0, clear_units/0, put_back/1]).

table() ->
    case erlang:get(unit_driver_table) of
        undefined ->
            Table = ets:new(unit_driver, [set, private]),
            erlang:put(unit_driver_table, Table),
            Table;
        Table -> Table
    end.

%% A key that is a string names a setting of the test (the rules, the join): its value is kept
%% in the process dictionary inside a fun, which is neither copied by a read (an ETS read copies
%% the whole value, and the rules hold the client's tables) nor printed by a crash report.
setting(Key) -> {unit_driver_setting, Key}.

%% The value kept under the key, or `{error, nil}`.
recall(Key) when is_binary(Key) ->
    case erlang:get(setting(Key)) of
        undefined -> {error, nil};
        Held -> {ok, Held()}
    end;
recall(Whole) ->
    Key = keyed(Whole),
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
remember(Key, Value) when is_binary(Key) ->
    Differs = case erlang:get(setting(Key)) of
        undefined -> false;
        Held -> Held() =/= Value
    end,
    erlang:put(setting(Key), fun() -> Value end),
    Differs;
remember(Whole, Value) ->
    Key = keyed(Whole),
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
replace(Key, Value) when is_binary(Key) ->
    erlang:put(setting(Key), fun() -> Value end),
    nil;
replace(Whole, Value) ->
    Key = keyed(Whole),
    Slot = erlang:phash2(Key),
    Bucket = case ets:lookup(table(), Slot) of [] -> []; [{_, Held}] -> Held end,
    ets:insert(table(), {Slot, lists:keystore(Key, 1, Bucket, {Key, Value})}),
    nil.

%% A connection state as the table keys it: the game's tables a state holds (inside its settings)
%% are left out, because hashing and copying them, megabytes of a test's planted tables, for every
%% step took minutes of an explored walk. The tables of one test are one value, so no two states
%% of it differ only by them.
%% The key of a state, from the last few states keyed (a step asks for the state it just made
%% several times, and comparing a state with itself costs nothing). Kept in a fun, so that a crash
%% report does not print the states.
keyed(Whole) ->
    Recent = case erlang:get(unit_driver_recent) of undefined -> []; Held -> Held() end,
    case lists:keyfind(Whole, 1, Recent) of
        {Whole, Key} -> Key;
        false ->
            Key = stripped(Whole),
            Latest = lists:sublist([{Whole, Key} | Recent], 8),
            erlang:put(unit_driver_recent, fun() -> Latest end),
            Key
    end.

stripped(Term) when is_tuple(Term), tuple_size(Term) > 0 ->
    case element(1, Term) of
        settings -> left_out;
        tables -> left_out;
        _ -> list_to_tuple([stripped(Element) || Element <- tuple_to_list(Term)])
    end;
stripped([Head | Tail]) -> [stripped(Head) | stripped(Tail)];
stripped(Term) when is_map(Term) -> maps:map(fun(_, Value) -> stripped(Value) end, Term);
stripped(Term) -> Term.

coerce(Value) -> Value.

%% Whether the value is a tuple whose first element is the atom, or the atom.
tagged(Value, Tag) ->
    Atom = binary_to_atom(Tag, utf8),
    (is_tuple(Value) andalso tuple_size(Value) > 0 andalso element(1, Value) =:= Atom)
        orelse Value =:= Atom.

%% Every unit and setting kept, to be put back by `put_back`.
kept() ->
    {ets:tab2list(table()),
     [Entry || {{unit_driver_setting, _}, _} = Entry <- erlang:get()]}.

%% Keeps exactly the units and settings `kept` returned.
put_back({Objects, Settings}) ->
    Table = table(),
    ets:delete_all_objects(Table),
    ets:insert(Table, Objects),
    [erlang:erase(Key) || {{unit_driver_setting, _} = Key, _} <- erlang:get()],
    [erlang:put(Key, Held) || {Key, Held} <- Settings],
    nil.

%% No unit kept beside any state; the settings stay.
clear_units() ->
    ets:delete_all_objects(table()),
    nil.
