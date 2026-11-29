-module(table_cache_ffi).
-export([code_digest/1, unique/0, encode/1, decode/1]).

%% A number no other call of this VM has had, for the name of a file of its own.
unique() -> erlang:unique_integer([positive]).

%% SHA-256, as upper-case hex, over the name and MD5 of every module the roots
%% reach, followed through the imports of each module's compiled file, among the
%% modules of the folder the first root was compiled to (the project's).
code_digest(Roots) ->
    Names = [binary_to_atom(Root) || Root <- Roots],
    Dir = filename:dirname(code:which(hd(Names))),
    Reached = reach(Names, Dir, #{}),
    Entries = lists:sort(maps:to_list(Reached)),
    Digest = crypto:hash(sha256, term_to_binary(Entries)),
    string:uppercase(binary:encode_hex(Digest)).

reach([], _Dir, Seen) ->
    Seen;
reach([Module | Rest], Dir, Seen) ->
    case maps:is_key(Module, Seen) of
        true ->
            reach(Rest, Dir, Seen);
        false ->
            case code:which(Module) of
                Path when is_list(Path) ->
                    case filename:dirname(Path) of
                        Dir ->
                            {ok, {_, Md5}} = beam_lib:md5(Path),
                            {ok, {_, [{imports, Imports}]}} =
                                beam_lib:chunks(Path, [imports]),
                            Called = lists:usort([M || {M, _, _} <- Imports]),
                            reach(Called ++ Rest, Dir, Seen#{Module => Md5});
                        _ ->
                            reach(Rest, Dir, Seen)
                    end;
                _ ->
                    reach(Rest, Dir, Seen)
            end
    end.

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
