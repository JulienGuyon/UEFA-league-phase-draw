# The "Draw matchups first" procedure (Section 3 of the paper): the official
# procedure of the UEFA league phase draws.

"""
    SchedulingMode

How [`DrawMatchupsFirst`](@ref) handles the scheduling constraint, i.e. the
requirement that the drawn matchups fit in ``m = pk`` match days.

- `IgnoreScheduling`: the constraint is ignored. The outcome may need an extra
  match day (see Section 3.3 of the paper).
- `JointScheduling`: the constraint is part of the integer program solved at
  every step (variables ``x_{ijt}`` of the paper).
- `LazyScheduling`: same guarantee as `JointScheduling`, usually much faster.
  The program is first solved without match days; the complete draw it returns
  is then scheduled separately. If that draw fits in ``m`` match days it proves
  that the candidate is admissible. Only if it does not is the joint program
  solved.
"""
@enum SchedulingMode IgnoreScheduling JointScheduling LazyScheduling

"""
    DrawMatchupsFirst(; randomized = false, scheduling = LazyScheduling)

Teams are drawn one at a time and their opponents are drawn pot by pot, among the
options that do not lead to a dead end.

In the official order (`randomized = false`), pots are emptied one after the
other, the teams of a pot coming in random order; the opponents of a team are
drawn from its own pot first, then from the following pots (those from the
previous pots are already known). With `randomized = true`, all teams come in
random order, and so do the opponent pots of each team.

How opponents and venues are drawn depends on the [`HomeAwayRule`](@ref):

- [`BalancedPerPot`](@ref): the missing opponents of a pot are drawn together
  with their venues, uniformly among the admissible options: a (home, away) pair
  when `k = 2`, a (home, home, away, away) quadruplet when `k = 4`;
- [`BalancedPerPotPair`](@ref): the opponents are drawn first, uniformly among
  the admissible ones; their venues are then drawn uniformly among the
  allocations that keep the draw completable. When `k = 1`, this is a coin toss
  whenever the venue is not forced.

See [`SchedulingMode`](@ref) for the `scheduling` option.
"""
Base.@kwdef struct DrawMatchupsFirst <: DrawMethod
    randomized::Bool = false
    scheduling::SchedulingMode = LazyScheduling
end

"Reusable data of one worker for [`DrawMatchupsFirst`](@ref)."
mutable struct MatchupsWorkspace{C<:Competition,O}
    const competition::C
    const method::DrawMatchupsFirst
    const optimizer::O
    const state::DrawState{C}
    const model::MatchupModel
    """
    A complete draw known to satisfy every constraint and to contain all the
    matches drawn so far. Any candidate it contains is admissible without
    solving anything.
    """
    const completion::BitMatrix
    has_completion::Bool
    const statistics::DrawStatistics
end

function workspace(method::DrawMatchupsFirst, competition::Competition, optimizer)
    n = nteams(competition)
    model = MatchupModel(competition, optimizer; scheduling = method.scheduling == JointScheduling)
    return MatchupsWorkspace(
        competition, method, optimizer, DrawState(competition), model,
        falses(n, n), false, DrawStatistics(),
    )
end

function reset!(ws::MatchupsWorkspace)
    for (home, away) in ws.state.matches
        release_match!(ws.model, home, away)
    end
    reset!(ws.state)
    reset!(ws.statistics)
    return ws
end

function draw!(rng::AbstractRNG, ws::MatchupsWorkspace)
    reset!(ws)
    for (team, opponent_pots) in drawing_order(rng, ws.method, ws.competition.format)
        for pot in opponent_pots
            draw_opponents!(rng, ws, team, pot)
        end
    end
    return DrawOutcome(copy(ws.state.matches))
end

"""
    drawing_order(rng, method, format) -> Vector{Tuple{Int,Vector{Int}}}

Order in which teams are drawn, each with the order of its opponent pots.
"""
function drawing_order(rng::AbstractRNG, method::DrawMatchupsFirst, format::Format)
    pots = 1:format.npots
    if method.randomized
        return [(team, shuffle(rng, pots)) for team in shuffle(rng, 1:nteams(format))]
    end
    return [
        (team, collect(pot:format.npots))
        for pot in pots for team in shuffle(rng, pot_members(format, pot))
    ]
end

# ---------------------------------------------------------------------------
# One step of the draw: the opponents of `team` in pot `pot`
# ---------------------------------------------------------------------------

"""
    draw_opponents!(rng, ws, team, pot)

Draw the opponents of `team` in pot `pot` that are not known yet, with their
venues, and record the corresponding matches.

The draw is uniform over the admissible options. It is done by rejection:
options that pass the cheap filter [`is_plausible`](@ref) are tried in random
order and the first admissible one is kept, which avoids testing them all.
"""
function draw_opponents!(
    rng::AbstractRNG,
    ws::MatchupsWorkspace{<:Competition{BalancedPerPot}},
    team::Integer,
    pot::Integer,
)
    state = ws.state
    format = ws.competition.format
    half = format.opponents_per_pot ÷ 2
    nhome = half - state.home_count[team, pot]
    naway = half - state.away_count[team, pot]
    nhome == 0 && naway == 0 && return nothing

    can_host = filter(j -> is_plausible(state, team, j), pot_members(format, pot))
    can_visit = filter(j -> is_plausible(state, j, team), pot_members(format, pot))
    candidates = Vector{Tuple{Int,Int}}[]
    for hosted in combinations(can_host, nhome)
        for visited in combinations(setdiff(can_visit, hosted), naway)
            respects_association_limit(state, team, vcat(hosted, visited)) || continue
            matches = Tuple{Int,Int}[(team, j) for j in hosted]
            append!(matches, Tuple{Int,Int}[(j, team) for j in visited])
            push!(candidates, matches)
        end
    end

    for matches in shuffle!(rng, candidates)
        if is_admissible!(ws, matches)
            commit!(ws, matches)
            return nothing
        end
    end
    throw(DeadEndError("no admissible opponents for team $team in pot $pot"))
end

function draw_opponents!(
    rng::AbstractRNG,
    ws::MatchupsWorkspace{<:Competition{BalancedPerPotPair}},
    team::Integer,
    pot::Integer,
)
    state = ws.state
    format = ws.competition.format
    nmissing = format.opponents_per_pot - nopponents(state, team, pot)
    nmissing == 0 && return nothing

    eligible = filter(pot_members(format, pot)) do j
        is_plausible(state, team, j) || is_plausible(state, j, team)
    end
    for opponents in shuffle!(rng, collect(combinations(eligible, nmissing)))
        respects_association_limit(state, team, opponents) || continue
        options = admissible_venues(ws, team, opponents)
        isempty(options) && continue   # these opponents lead to a dead end
        if length(options) > 1
            append!(ws.statistics.venue_draws, [(team, j) for j in opponents])
        end
        commit!(ws, rand(rng, options))
        return nothing
    end
    throw(DeadEndError("no admissible opponents for team $team in pot $pot"))
end

"""
    admissible_venues(ws, team, opponents) -> Vector{Vector{Tuple{Int,Int}}}

All the ways to allocate venues to the matches of `team` against `opponents`
that keep the draw completable, each given as a list of `(home, away)` matches.
"""
function admissible_venues(ws::MatchupsWorkspace, team::Integer, opponents)
    options = Vector{Tuple{Int,Int}}[]
    for at_home in Iterators.product(ntuple(_ -> (true, false), length(opponents))...)
        matches = Tuple{Int,Int}[h ? (team, j) : (j, team) for (h, j) in zip(at_home, opponents)]
        all(match -> is_plausible(ws.state, match...), matches) || continue
        is_admissible!(ws, matches) && push!(options, matches)
    end
    return options
end

# ---------------------------------------------------------------------------
# Dead-end detection
# ---------------------------------------------------------------------------

"""
    is_admissible!(ws, matches) -> Bool

Whether the draw can still be completed if `matches` are added to the matches
already drawn. This is how dead ends are avoided: the variables of the matches
already drawn and of the candidate `matches` are fixed to 1 in the integer
program, and the candidate is admissible if and only if the program is feasible.

The complete draw returned by the solver is kept: a later candidate that it
contains is admissible without solving anything.
"""
function is_admissible!(ws::MatchupsWorkspace, matches)
    if ws.has_completion && all(match -> ws.completion[match...], matches)
        ws.statistics.shortcuts += 1
        return true
    end
    return solve_with!(ws, matches)
end

"Record the admissible `matches` as drawn."
function commit!(ws::MatchupsWorkspace, matches)
    # The known complete draw remains valid only if it contains the new matches.
    ws.has_completion = ws.has_completion && all(match -> ws.completion[match...], matches)
    for (home, away) in matches
        fix_match!(ws.model, home, away)
        record!(ws.state, home, away)
    end
    return ws
end

function solve_with!(ws::MatchupsWorkspace, matches)
    for (home, away) in matches
        fix_match!(ws.model, home, away)
    end
    ws.statistics.solves += 1
    feasible = is_feasible(ws.model)
    feasible && read_completion!(ws.completion, ws.model)
    for (home, away) in matches
        release_match!(ws.model, home, away)
    end
    feasible || return false

    if ws.method.scheduling == LazyScheduling
        # The solver returned a complete draw; if it fits in m match days, it
        # proves that the candidate is admissible. Otherwise (a rare event), the
        # joint program decides.
        ws.statistics.schedule_checks += 1
        format = ws.competition.format
        if !is_schedulable(completion_matches(ws.completion), format, ws.optimizer)
            ws.has_completion = false
            return solve_jointly!(ws, matches)
        end
    end
    ws.has_completion = true
    return true
end

"Decide the admissibility of `matches` with the joint (matchups and match days) program."
function solve_jointly!(ws::MatchupsWorkspace, matches)
    ws.statistics.joint_solves += 1
    joint = MatchupModel(ws.competition, ws.optimizer; scheduling = true)
    for (home, away) in Iterators.flatten((ws.state.matches, matches))
        fix_match!(joint, home, away)
    end
    is_feasible(joint) || return false
    read_completion!(ws.completion, joint)
    ws.has_completion = true
    return true
end
