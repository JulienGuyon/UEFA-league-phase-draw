# Integer program of the "Draw matchups first" procedure (Section 3.2 of the paper).

"""
    MatchupModel(competition, optimizer; scheduling = false)

Integer program whose solutions are the complete draws of `competition`.

The binary variable `hosts[i, j]` equals 1 when team `i` plays at home against
team `j`. The constraints are:

1. a team does not play against itself, nor against a team it may not meet;
2. two teams meet at most once;
3. each team faces exactly `k` opponents from each pot;
4. each team plays as many home as away matches against each group of pots
   (see [`HomeAwayRule`](@ref));
5. no team has more opponents from one association than allowed.

With `scheduling = true`, the model also requires the matchups to fit in
``m = pk`` match days: binary variables `plays[{i, j}, t]` assign each match to a
match day and every team plays exactly one match per match day. Without it, a
solution may be a draw that needs an extra match day.

Matches already drawn are imposed with [`fix_match!`](@ref): the draw can still be
completed if and only if the model remains feasible (see [`is_feasible`](@ref)).
The model is built once and reused for all the checks of a worker.
"""
struct MatchupModel
    model::Model
    hosts::Matrix{VariableRef}
    with_scheduling::Bool
end

function MatchupModel(competition::Competition, optimizer; scheduling::Bool = false)
    format = competition.format
    n, k = nteams(format), format.opponents_per_pot
    pots = 1:format.npots
    model = new_model(optimizer)

    @variable(model, hosts[1:n, 1:n], Bin)

    # 1. Matches that the rules exclude (including a team against itself).
    for i in 1:n, j in 1:n
        compatible(competition, i, j) || fix(hosts[i, j], 0)
    end

    # 2. Two teams meet at most once.
    @constraint(model, [i in 1:n, j in (i + 1):n], hosts[i, j] + hosts[j, i] <= 1)

    # 3. Exactly k opponents from each pot.
    @constraint(model, [i in 1:n, pot in pots],
        sum(hosts[i, j] + hosts[j, i] for j in pot_members(format, pot)) == k)

    # 4. Home/away balance against each group of pots. Together with 3, this
    #    also sets the number of away matches.
    for i in 1:n, (g, group) in enumerate(competition.pot_groups)
        @constraint(model,
            sum(hosts[i, j] for pot in group for j in pot_members(format, pot)) ==
            home_quota(competition, g))
    end

    # 5. Maximum number of opponents from any association.
    limit = competition.association_rules.max_opponents_per_association
    if limit !== nothing
        for i in 1:n, members in competition.association_members
            opponents = filter(j -> compatible(competition, i, j), members)
            length(opponents) > limit || continue   # cannot be violated
            @constraint(model, sum(hosts[i, j] + hosts[j, i] for j in opponents) <= limit)
        end
    end

    scheduling && add_scheduling_constraint!(model, hosts, competition)
    return MatchupModel(model, hosts, scheduling)
end

"""
Add the scheduling constraint to a matchup model: every match is assigned to one
of the ``m`` match days and each team plays exactly one match per match day.
"""
function add_scheduling_constraint!(model::Model, hosts, competition::Competition)
    n, days = nteams(competition), 1:nmatchdays(competition)
    pairs = [(i, j) for i in 1:n for j in (i + 1):n if compatible(competition, i, j)]
    @variable(model, plays[pairs, days], Bin)

    # A match is scheduled on exactly one match day, if and only if it is drawn.
    @constraint(model, [(i, j) in pairs],
        sum(plays[(i, j), t] for t in days) == hosts[i, j] + hosts[j, i])

    # Each team plays exactly one match per match day.
    pairs_of = [filter(pair -> i in pair, pairs) for i in 1:n]
    @constraint(model, [i in 1:n, t in days], sum(plays[pair, t] for pair in pairs_of[i]) == 1)
    return model
end

"Impose that `home` hosts `away`."
fix_match!(mm::MatchupModel, home::Integer, away::Integer) = fix(mm.hosts[home, away], 1)

"Lift the constraint that `home` hosts `away`."
release_match!(mm::MatchupModel, home::Integer, away::Integer) = unfix(mm.hosts[home, away])

"""
    is_feasible(mm::MatchupModel) -> Bool

Whether a complete draw exists that contains all the matches imposed with
[`fix_match!`](@ref). If not, these matches lead to a dead end.
"""
is_feasible(mm::MatchupModel) = solve_feasibility!(mm.model)

"""
    read_completion!(completion, mm)

After a successful [`is_feasible`](@ref), store in the matrix `completion` the
complete draw found by the solver: `completion[i, j]` is true when `i` hosts `j`.
"""
function read_completion!(completion::BitMatrix, mm::MatchupModel)
    for index in eachindex(mm.hosts)
        completion[index] = value(mm.hosts[index]) > 0.5
    end
    return completion
end

"Matches `(home, away)` of the complete draw stored in `completion`."
completion_matches(completion::BitMatrix) =
    [(index[1], index[2]) for index in findall(completion)]
