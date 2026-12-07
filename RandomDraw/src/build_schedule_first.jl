# The "Build schedule first" procedure (Section 4 of the paper).

"""
    BuildScheduleFirst(template; randomized = false)

The draw graph is fixed beforehand by a [`DrawTemplate`](@ref) and the draw
assigns each team to a placeholder of its pot.

Placeholders are filled one at a time: in the order of their numbers, or in
random order with `randomized = true`. The team of a placeholder is drawn
uniformly among the teams of its pot that do not lead to a dead end.
"""
struct BuildScheduleFirst <: DrawMethod
    template::DrawTemplate
    randomized::Bool
end

BuildScheduleFirst(template::DrawTemplate; randomized::Bool = false) =
    BuildScheduleFirst(template, randomized)

"""
    AssignmentModel(competition, template, optimizer)

Integer program whose solutions are the valid assignments of the teams of
`competition` to the placeholders of `template` (Section 4.3 of the paper).

The binary variable `assign[i, s]`, defined when team `i` and placeholder `s`
are in the same pot, equals 1 when `i` is assigned to `s`. The constraints are:

1. each team gets one placeholder and each placeholder one team;
2. two teams that may not meet (same association, or forbidden matchup) are not
   assigned to adjacent placeholders;
3. no placeholder has more adjacent teams from one association than allowed.

Assignments already drawn are imposed by fixing their variables to 1: the draw
can still be completed if and only if the model remains feasible.
"""
struct AssignmentModel{A}
    model::Model
    assign::A
end

function AssignmentModel(competition::Competition, template::DrawTemplate, optimizer)
    format = competition.format
    format == template.format || throw(ArgumentError(
        "the template has format $(template.format), the competition $format",
    ))
    n = nteams(format)
    same_pot(i, s) = pot_of(format, i) == pot_of(format, s)
    model = new_model(optimizer)

    @variable(model, assign[i in 1:n, s in 1:n; same_pot(i, s)], Bin)

    # 1. A one-to-one assignment within each pot.
    @constraint(model, [i in 1:n], sum(assign[i, s] for s in 1:n if same_pot(i, s)) == 1)
    @constraint(model, [s in 1:n], sum(assign[i, s] for i in 1:n if same_pot(i, s)) == 1)

    # Number of teams among `teams` assigned to placeholder `s`.
    occupancy(teams, s) = sum(assign[i, s] for i in teams if same_pot(i, s); init = AffExpr(0.0))

    # 2. Teams that may not meet are not on adjacent placeholders: at most one
    #    team of each such set on the two ends of a match.
    for teams in incompatible_sets(competition), (a, b) in template.matches
        on_match = occupancy(teams, a) + occupancy(teams, b)
        length(on_match.terms) >= 2 && @constraint(model, on_match <= 1)
    end

    # 3. Maximum number of opponents from any association.
    limit = competition.association_rules.max_opponents_per_association
    if limit !== nothing
        for members in competition.association_members, s in 1:n
            length(members) > limit || continue
            around = sum(occupancy(members, t) for t in template.neighbors[s])
            length(around.terms) > limit && @constraint(model, around <= limit)
        end
    end
    return AssignmentModel(model, assign)
end

"Sets of teams no two of which may be drawn against each other."
function incompatible_sets(competition::Competition)
    sets = Vector{Int}[]
    if competition.association_rules.forbid_same_association
        append!(sets, filter(members -> length(members) >= 2, competition.association_members))
    end
    for index in findall(competition.forbidden)
        i, j = Tuple(index)
        i < j && push!(sets, [i, j])
    end
    return sets
end

"Reusable data of one worker for [`BuildScheduleFirst`](@ref)."
mutable struct TemplateWorkspace{C<:Competition,A}
    const competition::C
    const method::BuildScheduleFirst
    const model::AssignmentModel{A}
    "`team_at[s]`: team assigned to placeholder `s`, 0 if none yet."
    const team_at::Vector{Int}
    "A complete valid assignment containing all the assignments drawn so far."
    const completion::Vector{Int}
    has_completion::Bool
    const statistics::DrawStatistics
end

function workspace(method::BuildScheduleFirst, competition::Competition, optimizer)
    n = nteams(competition)
    model = AssignmentModel(competition, method.template, optimizer)
    return TemplateWorkspace(
        competition, method, model, zeros(Int, n), zeros(Int, n), false, DrawStatistics(),
    )
end

function reset!(ws::TemplateWorkspace)
    for (s, team) in enumerate(ws.team_at)
        team == 0 || unfix(ws.model.assign[team, s])
    end
    fill!(ws.team_at, 0)
    reset!(ws.statistics)
    return ws
end

function draw!(rng::AbstractRNG, ws::TemplateWorkspace)
    reset!(ws)
    format = ws.competition.format
    template = ws.method.template
    n = nteams(format)
    order = ws.method.randomized ? shuffle(rng, 1:n) : collect(1:n)
    for s in order
        # Rejection method: teams of the pot still available, in random order;
        # the first one that does not lead to a dead end is drawn.
        available = setdiff(pot_members(format, pot_of(format, s)), ws.team_at)
        chosen = findfirst(team -> is_admissible!(ws, team, s), shuffle!(rng, available))
        chosen === nothing && throw(DeadEndError("no admissible team for placeholder $s"))
        commit!(ws, available[chosen], s)
    end
    matches = [(ws.team_at[a], ws.team_at[b]) for (a, b) in template.matches]
    return DrawOutcome(matches, copy(ws.team_at), template.oriented)
end

"""
    is_admissible!(ws, team, placeholder) -> Bool

Whether the draw can still be completed if `team` is assigned to `placeholder`:
the variables of the assignments already drawn and of the candidate are fixed
to 1, and the candidate is admissible if and only if the program is feasible.
"""
function is_admissible!(ws::TemplateWorkspace, team::Integer, placeholder::Integer)
    if ws.has_completion && ws.completion[placeholder] == team
        ws.statistics.shortcuts += 1
        return true
    end
    variable = ws.model.assign[team, placeholder]
    fix(variable, 1)
    ws.statistics.solves += 1
    feasible = solve_feasibility!(ws.model.model)
    if feasible
        for s in eachindex(ws.completion)
            members = pot_members(ws.competition.format, pot_of(ws.competition.format, s))
            ws.completion[s] = members[findfirst(i -> value(ws.model.assign[i, s]) > 0.5, members)]
        end
        ws.has_completion = true
    end
    unfix(variable)
    return feasible
end

"Record that `team` is assigned to `placeholder`."
function commit!(ws::TemplateWorkspace, team::Integer, placeholder::Integer)
    ws.has_completion = ws.has_completion && ws.completion[placeholder] == team
    fix(ws.model.assign[team, placeholder], 1)
    ws.team_at[placeholder] = team
    return ws
end
