# Competitions

One TOML file per competition and season. The file name (without `.toml`) is the
key used in `competition("...")` and in the names of the result files.

```toml
name = "UEFA Champions League 2024-25"

[rules]
opponents_per_pot = 2                # k
home_away = "per_pot"                # "per_pot": k/2 home and k/2 away opponents per pot (k even)
                                     # "per_pot_pair": pots paired (1,2), (3,4)..., k home and k away per pair
                                     # optional: per_pot when k is even, per_pot_pair otherwise
forbid_same_association = true       # two teams of the same association cannot meet
max_opponents_per_association = 2    # optional: omit for no limit
forbidden_matchups = [["Team A", "Team B"]]   # optional: other pairs that cannot meet

[[pots]]   # Pot 1; one [[pots]] table per pot, all of the same size (q)
teams = [
    { name = "Real", association = "Spain", elo = 1985, uefa = 136 },
    # ...
]
```

The order of the teams defines their numbers in the result files: the teams of
pot 1 are numbered 1 to q, those of pot 2 q + 1 to 2q, and so on.

Every numeric field of a team other than `name` and `association` is a strength
rating (here `elo` and `uefa`); a rating must be given for all teams or none.

## Sources

- `ucl_2024_25`, `uel_2024_25`: pots of the official draws of August 2024; Elo
  ratings and UEFA club coefficients at the time of the draw, as used in the paper.
