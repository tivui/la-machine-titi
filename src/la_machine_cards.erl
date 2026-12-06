%
% This file is part of La Machine
%
% Licensed under the Apache License, Version 2.0 (the "License");
% you may not use this file except in compliance with the License.
% You may obtain a copy of the License at
%
%    http://www.apache.org/licenses/LICENSE-2.0
%
% Unless required by applicable law or agreed to in writing, software
% distributed under the License is distributed on an "AS IS" BASIS,
% WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
% See the License for the specific language governing permissions and
% limitations under the License.
%
% SPDX-License-Identifier: Apache-2.0
%

%%-----------------------------------------------------------------------------
%% @doc Card game: bitmap of the cards already played in the current series,
%% and drawing without replacement. Pure functions, no hardware access.
%% Bit N-1 of the bitmap is set when card N (1-based) has been played.
%% @end
%%-----------------------------------------------------------------------------

-module(la_machine_cards).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").
-endif.

-export([
    empty/0,
    max_cards/0,
    is_played/2,
    mark_played/2,
    played_count/2,
    pick_unplayed/3
]).

-export_type([played/0]).

-define(BITMAP_BYTES, 16).
-define(MAX_CARDS, (?BITMAP_BYTES * 8)).

% 128 bits, one per card
-type played() :: binary().

-spec max_cards() -> pos_integer().
max_cards() -> ?MAX_CARDS.

-spec empty() -> played().
empty() -> <<0:(?BITMAP_BYTES * 8)>>.

-spec is_played(pos_integer(), played()) -> boolean().
is_played(Ix, Played) when Ix >= 1, Ix =< ?MAX_CARDS ->
    ByteIx = (Ix - 1) div 8,
    BitIx = (Ix - 1) rem 8,
    <<_:ByteIx/binary, Byte:8, _/binary>> = Played,
    (Byte band (1 bsl BitIx)) =/= 0.

-spec mark_played(pos_integer(), played()) -> played().
mark_played(Ix, Played) when Ix >= 1, Ix =< ?MAX_CARDS ->
    ByteIx = (Ix - 1) div 8,
    BitIx = (Ix - 1) rem 8,
    <<Head:ByteIx/binary, Byte:8, Tail/binary>> = Played,
    <<Head/binary, (Byte bor (1 bsl BitIx)):8, Tail/binary>>.

%% @doc Number of cards among 1..Count that are already played.
-spec played_count(non_neg_integer(), played()) -> non_neg_integer().
played_count(Count, Played) ->
    length([Ix || Ix <- lists:seq(1, Count), is_played(Ix, Played)]).

%% @doc Pick a card among 1..Count that is not played yet.
%% Rnd is a random non-negative integer chosen by the caller (this function is
%% deterministic so that it can be tested). Returns all_played if there is
%% nothing left to draw.
-spec pick_unplayed(non_neg_integer(), played(), non_neg_integer()) ->
    {ok, pos_integer()} | all_played.
pick_unplayed(Count, Played, Rnd) when Count =< ?MAX_CARDS ->
    case [Ix || Ix <- lists:seq(1, Count), not is_played(Ix, Played)] of
        [] -> all_played;
        Free -> {ok, lists:nth(1 + (Rnd rem length(Free)), Free)}
    end.

-ifdef(TEST).
empty_test_() ->
    [
        ?_assertEqual(16, byte_size(empty())),
        ?_assertEqual(false, is_played(1, empty())),
        ?_assertEqual(false, is_played(128, empty())),
        ?_assertEqual(0, played_count(92, empty()))
    ].

mark_played_test_() ->
    P1 = mark_played(1, empty()),
    P9 = mark_played(9, P1),
    P128 = mark_played(128, P9),
    [
        ?_assertEqual(<<1, 0:120>>, P1),
        ?_assertEqual(<<1, 1, 0:112>>, P9),
        ?_assertEqual(16, byte_size(P128)),
        ?_assert(is_played(1, P128)),
        ?_assert(is_played(9, P128)),
        ?_assert(is_played(128, P128)),
        ?_assertNot(is_played(2, P128)),
        ?_assertNot(is_played(8, P128)),
        ?_assertNot(is_played(127, P128)),
        % marking twice is idempotent
        ?_assertEqual(P128, mark_played(128, P128)),
        ?_assertEqual(3, played_count(128, P128)),
        ?_assertEqual(2, played_count(92, P128))
    ].

pick_unplayed_test_() ->
    [
        ?_assertEqual({ok, 1}, pick_unplayed(3, empty(), 0)),
        ?_assertEqual({ok, 3}, pick_unplayed(3, empty(), 2)),
        % Rnd wraps around the free list
        ?_assertEqual({ok, 1}, pick_unplayed(3, empty(), 3)),
        ?_assertEqual({ok, 2}, pick_unplayed(3, mark_played(1, empty()), 0)),
        ?_assertEqual({ok, 3}, pick_unplayed(3, mark_played(1, empty()), 1)),
        ?_assertEqual(all_played, pick_unplayed(0, empty(), 0)),
        ?_assertEqual(
            all_played,
            pick_unplayed(2, mark_played(2, mark_played(1, empty())), 7)
        ),
        % cards beyond Count are never drawn
        ?_assertEqual({ok, 1}, pick_unplayed(1, mark_played(2, empty()), 99))
    ].

%% Drawing every card of a series yields each card exactly once,
%% whatever the random numbers are.
full_series_test_() ->
    [
        ?_test(full_series(36, 7)),
        ?_test(full_series(72, 12345)),
        ?_test(full_series(92, 987654321)),
        ?_test(full_series(1, 0)),
        ?_test(full_series(128, 3))
    ].

full_series(Count, Seed) ->
    {Drawn, Played} = draw_all(Count, empty(), Seed, []),
    ?assertEqual(Count, length(Drawn)),
    ?assertEqual(lists:seq(1, Count), lists:sort(Drawn)),
    ?assertEqual(Count, played_count(Count, Played)),
    ?assertEqual(all_played, pick_unplayed(Count, Played, Seed)).

draw_all(Count, Played, Seed, Acc) ->
    case pick_unplayed(Count, Played, Seed) of
        all_played ->
            {Acc, Played};
        {ok, Ix} ->
            ?assertNot(lists:member(Ix, Acc)),
            % cheap deterministic pseudo random sequence
            NextSeed = (Seed * 1103515245 + 12345) band 16#FFFFFFFFFFFF,
            draw_all(Count, mark_played(Ix, Played), NextSeed, [Ix | Acc])
    end.
-endif.
