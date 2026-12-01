-module(table_cache_ffi).
-export([code_digest/2, project_folder/0, unique/0, touch/1, encode/1, decode/1,
         plant_module/3]).

%% A name no other call of this machine has had, for the file of one save: the
%% operating system process and a number of this VM.
unique() ->
    iolist_to_binary([os:getpid(), $-, integer_to_list(erlang:unique_integer([positive]))]).

%% The folder the project's compiled modules are in.
project_folder() ->
    unicode:characters_to_binary(filename:dirname(code:which(genesis_prime))).

%% Sets the modification and access time of a file to now.
touch(Path) ->
    _ = file:change_time(Path, calendar:local_time()),
    nil.

%% SHA-256, as upper-case hex, over the name and MD5 of every compiled module in
%% Folder named genesis_prime, genesis_prime@..., tools@..., bots@... or load@..., and of the modules Extra names.
code_digest(Folder, Extra) ->
    Wanted = [binary_to_list(E) || E <- Extra],
    Files = filelib:wildcard("*.beam", binary_to_list(Folder)),
    Names = [filename:rootname(F) || F <- Files],
    Chosen = [N || N <- Names, is_project(N) orelse lists:member(N, Wanted)],
    Entries = [{N, element(2, element(2, beam_lib:md5(
                  filename:join(binary_to_list(Folder), N ++ ".beam"))))}
               || N <- lists:sort(Chosen)],
    Digest = crypto:hash(sha256, term_to_binary(Entries)),
    string:uppercase(binary:encode_hex(Digest)).

is_project("genesis_prime") -> true;
is_project("genesis_prime@" ++ _) -> true;
is_project("tools@" ++ _) -> true;
is_project("bots@" ++ _) -> true;
is_project("load@" ++ _) -> true;
is_project(_) -> false.

%% Compiles Source (the text of one module) into Folder/Name.beam, for a test of
%% the digest.
plant_module(Folder, Name, Source) ->
    {ok, Tokens, _} = erl_scan:string(binary_to_list(Source)),
    Forms = split_forms(Tokens, [], []),
    {ok, _, Beam} = compile:forms(
        [{attribute, 1, module, binary_to_atom(Name)} | Forms], [binary]),
    ok = file:write_file(
        filename:join(binary_to_list(Folder), binary_to_list(Name) ++ ".beam"), Beam),
    nil.

split_forms([], _, Acc) ->
    lists:reverse(Acc);
split_forms([{dot, _} = Dot | Rest], Cur, Acc) ->
    {ok, Form} = erl_parse:parse_form(lists:reverse([Dot | Cur])),
    split_forms(Rest, [], [Form | Acc]);
split_forms([T | Rest], Cur, Acc) ->
    split_forms(Rest, [T | Cur], Acc).

%% The saved tables as bytes and back. Bytes that do not decode to the saved form
%% (a map of tables and a map of derived values, and the digest) are an error,
%% which the cache answers by building the tables again.
encode(Saved) -> term_to_binary(Saved).

decode(Bytes) ->
    try binary_to_term(Bytes) of
        {saved, {Tables, Derived}, Digest} = Saved
          when is_map(Tables), is_map(Derived), is_binary(Digest) ->
            {ok, Saved};
        _ ->
            {error, nil}
    catch
        error:badarg -> {error, nil}
    end.
