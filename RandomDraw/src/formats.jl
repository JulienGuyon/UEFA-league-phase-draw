# Tournament formats and home/away rules.

"""
    Format(npots, teams_per_pot, opponents_per_pot)

Format of an incomplete round-robin tournament with seeding pots, written
``(p, q, k)`` in the paper: `npots` (``p``) pots of `teams_per_pot` (``q``) teams,
each team facing `opponents_per_pot` (``k``) distinct opponents from every pot,
its own pot included.

Teams are numbered `1:nteams(format)` pot by pot: pot `x` holds teams
`(x - 1) * q + 1` to `x * q`.

# Examples
```julia
Format(4, 9, 2)   # UEFA Champions League and Europa League
Format(6, 6, 1)   # UEFA Conference League
Format(3, 6, 2)   # UEFA Women's Champions League
```
"""
struct Format
    npots::Int
    teams_per_pot::Int
    opponents_per_pot::Int

    function Format(npots::Integer, teams_per_pot::Integer, opponents_per_pot::Integer)
        npots >= 1 || throw(ArgumentError("a format needs at least one pot, got $npots"))
        1 <= opponents_per_pot <= teams_per_pot - 1 || throw(ArgumentError(
            "a team must face between 1 and q - 1 = $(teams_per_pot - 1) opponents " *
            "per pot, got k = $opponents_per_pot",
        ))
        # Inside a pot, the matches form a k-regular graph on q vertices.
        iseven(teams_per_pot * opponents_per_pot) || throw(ArgumentError(
            "q * k must be even, got q = $teams_per_pot and k = $opponents_per_pot",
        ))
        return new(npots, teams_per_pot, opponents_per_pot)
    end
end

"Number of teams, ``n = pq``."
nteams(format::Format) = format.npots * format.teams_per_pot

"Number of match days of a compact schedule, ``m = pk``: one match per team per day."
nmatchdays(format::Format) = format.npots * format.opponents_per_pot

"Total number of matches, ``nm / 2``."
nmatches(format::Format) = nteams(format) * nmatchdays(format) ÷ 2

"Pot of team (or placeholder) `i`."
pot_of(format::Format, i::Integer) = (i - 1) ÷ format.teams_per_pot + 1

"Indices of the teams (or placeholders) of pot `pot`."
function pot_members(format::Format, pot::Integer)
    q = format.teams_per_pot
    return ((pot - 1) * q + 1):(pot * q)
end

function Base.show(io::IO, format::Format)
    print(io, "Format(p = ", format.npots, ", q = ", format.teams_per_pot,
        ", k = ", format.opponents_per_pot, ")")
end

"""
    HomeAwayRule

How home and away matches are balanced. A rule partitions the pots into groups
(see [`pot_groups`](@ref)); against the teams of each group, every team plays as
many matches at home as away.
"""
abstract type HomeAwayRule end

"""
    BalancedPerPot()

Each team plays `k / 2` home and `k / 2` away matches against each pot. Requires an
even `k`. This is the rule of the UEFA Champions League (one home and one away
opponent per pot).
"""
struct BalancedPerPot <: HomeAwayRule end

"""
    BalancedPerPotPair()

Pots are paired, (1, 2), (3, 4), and so on, and each team plays `k` home and `k`
away matches against each pair. Requires an even number of pots. This is the rule
of the UEFA Conference League (`k = 1`: one home and one away opponent per pair).
"""
struct BalancedPerPotPair <: HomeAwayRule end

"""
    pot_groups(rule, format)

Groups of pots within which home and away matches are balanced.
"""
pot_groups(::BalancedPerPot, format::Format) = [[pot] for pot in 1:format.npots]
pot_groups(::BalancedPerPotPair, format::Format) = [[pot, pot + 1] for pot in 1:2:format.npots]

"Throw an `ArgumentError` if `rule` cannot be applied to `format`."
function check_rule(::BalancedPerPot, format::Format)
    iseven(format.opponents_per_pot) || throw(ArgumentError(
        "BalancedPerPot needs an even number of opponents per pot, got $format",
    ))
    return nothing
end

function check_rule(::BalancedPerPotPair, format::Format)
    iseven(format.npots) || throw(ArgumentError(
        "BalancedPerPotPair needs an even number of pots, got $format",
    ))
    return nothing
end

"`BalancedPerPot` when `k` is even, `BalancedPerPotPair` otherwise."
function default_home_away_rule(format::Format)
    return iseven(format.opponents_per_pot) ? BalancedPerPot() : BalancedPerPotPair()
end
