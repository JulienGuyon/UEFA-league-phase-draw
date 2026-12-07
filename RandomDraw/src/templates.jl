# Draw graph templates for the "Build schedule first" procedure (Section 4).

"""
    DrawTemplate

A draw graph on placeholders: who plays whom, before teams are known.

Placeholders are numbered like teams (see [`Format`](@ref)): placeholder `s`
belongs to pot `pot_of(format, s)` and receives a team of that pot.

# Fields
- `name`: description of the template.
- `format`: the tournament [`Format`](@ref).
- `matches`: pairs of placeholders drawn against each other.
- `oriented`: whether the first placeholder of each pair plays at home. If
  `false`, the template does not specify venues.
- `matchdays`: match day of each match, or an empty vector if the template is
  not scheduled.
- `neighbors`: `neighbors[s]` lists the opponents of placeholder `s`.
"""
struct DrawTemplate
    name::String
    format::Format
    matches::Vector{Tuple{Int,Int}}
    oriented::Bool
    matchdays::Vector{Int}
    neighbors::Vector{Vector{Int}}

    function DrawTemplate(name, format::Format, matches, oriented::Bool, matchdays = Int[])
        isempty(matchdays) || length(matchdays) == length(matches) || throw(ArgumentError(
            "expected one match day per match",
        ))
        neighbors = [Int[] for _ in 1:nteams(format)]
        for (a, b) in matches
            push!(neighbors[a], b)
            push!(neighbors[b], a)
        end
        return new(name, format, matches, oriented, matchdays, neighbors)
    end
end

function Base.show(io::IO, template::DrawTemplate)
    print(io, "DrawTemplate(\"", template.name, "\", ", template.format, ", ",
        length(template.matches), " matches)")
end

"""
    draw_grid_template(format; home_away_rule = default) -> DrawTemplate

Canonical template built from the *draw grid* of Section 4.2: placeholders are
laid out in a grid with one row per pot and one column per rank, and a
placeholder plays against whole columns.

With ``k`` even, the placeholders of column ``c`` play at home against all the
placeholders of the ``k/2`` preceding columns and away against those of the
``k/2`` following columns, columns being ordered cyclically. For the UEFA
Champions League (``k = 2``), placeholder B4 hosts A3, B3, C3, D3 and visits
A5, B5, C5, D5.

With ``k`` odd (``q`` is then even), the same is done with the
``(k-1)/2`` preceding and following columns, and each placeholder also meets all
the placeholders of the opposite column, ``q/2`` columns away. In these last
matches, the placeholder of the lower column plays at home when the two pots
have the same parity, away otherwise, so that home and away matches are balanced
within each pair of pots (1, 2), (3, 4)...

The result satisfies the pot constraints and the home/away rule by construction
(see [`check_template`](@ref)); use [`find_schedule`](@ref) to schedule it.
"""
function draw_grid_template(
    format::Format;
    home_away_rule::HomeAwayRule = default_home_away_rule(format),
)
    check_rule(home_away_rule, format)
    p, q, k = format.npots, format.teams_per_pot, format.opponents_per_pot
    placeholder(pot, column) = (pot - 1) * q + column

    matches = Tuple{Int,Int}[]
    # Column c hosts the k ÷ 2 preceding columns.
    for offset in 1:(k ÷ 2), column in 1:q, host_pot in 1:p, guest_pot in 1:p
        guest_column = mod1(column - offset, q)
        push!(matches, (placeholder(host_pot, column), placeholder(guest_pot, guest_column)))
    end
    # k odd: column c also meets the opposite column.
    if isodd(k)
        for column in 1:(q ÷ 2), pot in 1:p, opposite_pot in 1:p
            low = placeholder(pot, column)
            high = placeholder(opposite_pot, column + q ÷ 2)
            push!(matches, iseven(pot + opposite_pot) ? (low, high) : (high, low))
        end
    end
    template = DrawTemplate("draw grid $format", format, matches, true)
    check_template(template; home_away_rule)
    return template
end

"""
    check_template(template; home_away_rule = default)

Throw an `ArgumentError` unless `template` is a valid draw graph for its format:
no repeated match, exactly `k` opponents per pot for each placeholder and, if the
template is oriented, the home/away rule.
"""
function check_template(
    template::DrawTemplate;
    home_away_rule::HomeAwayRule = default_home_away_rule(template.format),
)
    # A competition without association rules: only the format is checked.
    blank = synthetic_competition(template.format;
        home_away_rule,
        association_rules = AssociationRules(;
            forbid_same_association = false, max_opponents_per_association = nothing),
    )
    outcome = DrawOutcome(template.matches, Int[], template.oriented)
    problems = violations(blank, outcome)
    isempty(problems) || throw(ArgumentError(
        "invalid template \"$(template.name)\": " * join(first(problems, 5), "; "),
    ))
    if !isempty(template.matchdays)
        busy = Set{Tuple{Int,Int}}()   # (placeholder, match day)
        for ((a, b), day) in zip(template.matches, template.matchdays), s in (a, b)
            (s, day) in busy && throw(ArgumentError(
                "invalid template \"$(template.name)\": placeholder $s plays twice on match day $day",
            ))
            push!(busy, (s, day))
        end
    end
    return nothing
end

"""
    find_schedule(template, optimizer) -> Union{Nothing, DrawTemplate}

Schedule a template over ``m = pk`` match days. Return the scheduled template,
or `nothing` if the template needs more match days.
"""
function find_schedule(template::DrawTemplate, optimizer)
    matchdays = find_schedule(template.matches, template.format, optimizer)
    matchdays === nothing && return nothing
    return DrawTemplate(template.name, template.format, template.matches, template.oriented, matchdays)
end

# ---------------------------------------------------------------------------
# Templates stored in TOML files
# ---------------------------------------------------------------------------

const TEMPLATES_DIR = joinpath(dirname(@__DIR__), "data", "templates")

"""
    load_template(path) -> DrawTemplate

Read a template from a TOML file. See `data/templates/README.md` for the format.
"""
function load_template(path::AbstractString)
    data = TOML.parsefile(path)
    format = Format(data["npots"], data["teams_per_pot"], data["opponents_per_pot"])
    rows = data["matches"]
    matches = [(Int(row[1]), Int(row[2])) for row in rows]
    matchdays = all(row -> length(row) >= 3, rows) ? [Int(row[3]) for row in rows] : Int[]
    name = get(data, "name", splitext(basename(path))[1])
    return DrawTemplate(name, format, matches, data["oriented"], matchdays)
end

"""
    paper_ucl_template() -> DrawTemplate

The schedule template of the paper for the UEFA Champions League: an eight match
day schedule with the minimum of four breaks, optimised for the criteria of
Section 5 (see `scripts/optimise_ucl_template.jl`). It records opponents and
match days, not venues.
"""
paper_ucl_template() = load_template(joinpath(TEMPLATES_DIR, "ucl_paper_template.toml"))

"""
    ucl_counterexample_graph() -> DrawTemplate

The draw graph of Figure 3 of the paper: it satisfies the pot constraints of the
UEFA Champions League but has a cut vertex, so it cannot be scheduled in eight
match days. The stored match days are a nine-day schedule.
"""
ucl_counterexample_graph() = load_template(joinpath(TEMPLATES_DIR, "ucl_counterexample_graph.toml"))
