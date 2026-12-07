# State of a draw in progress: the matches drawn so far and the counters derived
# from them.

"""
    DrawState(competition)

Matches drawn so far in a draw of `competition`. A match is a pair
`(home, away)` of team indices.
"""
struct DrawState{C<:Competition}
    competition::C
    matches::Vector{Tuple{Int,Int}}
    "`met[i, j]`: teams `i` and `j` have been drawn against each other."
    met::BitMatrix
    "`home_count[i, x]`: home matches of team `i` against pot `x`."
    home_count::Matrix{Int}
    "`away_count[i, x]`: away matches of team `i` against pot `x`."
    away_count::Matrix{Int}
    "`association_count[i, a]`: opponents of team `i` from association `a`."
    association_count::Matrix{Int}
end

function DrawState(competition::Competition)
    n, p = nteams(competition), competition.format.npots
    return DrawState(
        competition,
        sizehint!(Tuple{Int,Int}[], nmatches(competition)),
        falses(n, n),
        zeros(Int, n, p),
        zeros(Int, n, p),
        zeros(Int, n, length(competition.associations)),
    )
end

function reset!(state::DrawState)
    empty!(state.matches)
    fill!(state.met, false)
    fill!(state.home_count, 0)
    fill!(state.away_count, 0)
    fill!(state.association_count, 0)
    return state
end

"Record that `home` hosts `away`."
function record!(state::DrawState, home::Integer, away::Integer)
    competition = state.competition
    format = competition.format
    push!(state.matches, (home, away))
    state.met[home, away] = state.met[away, home] = true
    state.home_count[home, pot_of(format, away)] += 1
    state.away_count[away, pot_of(format, home)] += 1
    state.association_count[home, competition.association_of[away]] += 1
    state.association_count[away, competition.association_of[home]] += 1
    return state
end

"Number of opponents of `team` already drawn from pot `pot`."
nopponents(state::DrawState, team::Integer, pot::Integer) =
    state.home_count[team, pot] + state.away_count[team, pot]

"Number of home matches of `team` already drawn against the pots of group `group`."
function home_matches(state::DrawState, team::Integer, group::Integer)
    return sum(state.home_count[team, pot] for pot in state.competition.pot_groups[group])
end

"Number of away matches of `team` already drawn against the pots of group `group`."
function away_matches(state::DrawState, team::Integer, group::Integer)
    return sum(state.away_count[team, pot] for pot in state.competition.pot_groups[group])
end

"""
    is_plausible(state, home, away) -> Bool

Cheap necessary conditions for `home` to host `away` given the matches already
drawn: the two teams may meet, have not met yet, and each still has room for the
other in terms of pot, venue and association quotas.

A plausible match may still lead to a dead end: only the integer program decides
(see `is_admissible!`). This filter merely spares solver calls.
"""
function is_plausible(state::DrawState, home::Integer, away::Integer)
    competition = state.competition
    format = competition.format
    compatible(competition, home, away) || return false
    state.met[home, away] && return false

    k = format.opponents_per_pot
    home_pot, away_pot = pot_of(format, home), pot_of(format, away)
    nopponents(state, home, away_pot) < k || return false
    nopponents(state, away, home_pot) < k || return false

    home_group = competition.group_of_pot[away_pot]   # group in which `home` hosts
    away_group = competition.group_of_pot[home_pot]   # group in which `away` travels
    home_matches(state, home, home_group) < home_quota(competition, home_group) || return false
    away_matches(state, away, away_group) < home_quota(competition, away_group) || return false

    limit = competition.association_rules.max_opponents_per_association
    if limit !== nothing
        association_of = competition.association_of
        state.association_count[home, association_of[away]] < limit || return false
        state.association_count[away, association_of[home]] < limit || return false
    end
    return true
end

"""
    respects_association_limit(state, team, opponents) -> Bool

Whether adding all of `opponents` keeps `team` within the maximum number of
opponents per association.
"""
function respects_association_limit(state::DrawState, team::Integer, opponents)
    competition = state.competition
    limit = competition.association_rules.max_opponents_per_association
    limit === nothing && return true
    association_of = competition.association_of
    for opponent in opponents
        a = association_of[opponent]
        added = count(o -> association_of[o] == a, opponents)
        state.association_count[team, a] + added <= limit || return false
    end
    return true
end
