# Test fixtures

`timeline-*.jsonl`: filed traces (`references/sim/vanilla/<sha>/traces/`, gitignored) cut to the
events `timeline.lua` reads, for `test_timeline.lua` (#765). Each is one attempt:

| File | Run tag | Game |
|---|---|---|
| `timeline-ch14-x741c-a1.jsonl` | `x741c-b640e-cs-s4003` | vanilla Ch14 s4003 attempt 1 |
| `timeline-ch10-x741d-a1.jsonl` | `x741d-b640e-cs-s4002` | vanilla Ch10 s4002 attempt 1 |
| `timeline-ch10-fx730a-a1.jsonl` | `fx730a-b640e-cs-s4002` | vanilla Ch10 s4002 attempt 1 |
| `timeline-ch9-v344-s4003-a1.jsonl` | `v344-cs-s4003` | vanilla Ch9 s4003 attempt 1 (the job record, #849; the second cut below) |

Cut with:

```sh
gzcat <trace>.jsonl.gz | jq -c 'select(.t=="phase" or .t=="act" or .t=="fell" or .t=="drop"
  or .t=="theft" or .t=="end" or (.t=="event" and .kind=="arrive"))
  | if .t=="phase" then {t,turn,phase,units:[.units[]|{id,charId,classId,faction,x,y,hp}
      + (if .fogged then {fogged} else {} end)]}
    elif .t=="act" then {t,turn,phase,id,to,fell}
    elif .t=="end" then {t,turn,record:(.record|{arrivals_seen,enemies_seen,explore,deaths,
      missed_recruits})}
    else . end'
```

The job record's fixture (#849) keeps the `start` event, the decisions that priced jobs and the
fields the record reads:

```sh
jq -c 'select(.t=="phase" or .t=="act" or .t=="fell" or .t=="drop"
  or .t=="theft" or .t=="end" or .t=="start" or (.t=="plan" and .jobs != null)
  or (.t=="event" and .kind=="arrive"))
  | if .t=="phase" then {t,turn,phase,units:[.units[]|{id,charId,classId,faction,x,y,hp}
      + (if .fogged then {fogged} else {} end) + (if .faction=="blue" then {items} else {} end)]}
    elif .t=="act" then {t,turn,phase,id,act,from,to,fell}
    elif .t=="start" then {t,turn,info:{team:{units:[.info.team.units[]|{charId,why,group,forced}]}},
      style:{aggression:.style.aggression,claims:.style.claims}}
    elif .t=="plan" then {t,turn,goals,ledger,march:[.march[]|{id,best:{admitted:.best.admitted,
      max_die:.best.max_die}}],jobs:[.jobs[]|{id,charId,goal,kind,x,y,at,turns,chance,loss,chosen}]}
    elif .t=="end" then {t,turn,record:(.record|{arrivals_seen,enemies_seen,explore,deaths,
      missed_recruits,recruits,talks,deployed,trades,bag,style:{aggression:.style.aggression}})}
    else . end'
```
