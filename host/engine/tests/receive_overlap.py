"""Pair receiver spillover with same-run controls. Offline EXR1 and trace joins only."""
import argparse
import json
from pathlib import Path

from fold_replay import runs, save_csv
from group_opportunity import observed
from host_compression import match
from presentation_report import summarize
from receive_path import MS, load, metric
from trace_report import read_trace


def controls(cases, normal, batches):
    """Keys denote the second ID. Preserve unmatched cases in exported results."""
    matched = dict(match(batches,cases,normal))
    for f in sorted(cases):
        yield f,matched.get(f)


def stages(rows):
    """Reject duplicated timestamps instead of taking the most favorable sample."""
    events = {}
    for r in rows:
        k = int(r["stage"])
        if k not in (2,3,4,5,6,7,21):
            continue
        e = events.setdefault(int(r["frame"]),{})
        e[k] = int(r["time_ns"]) if k not in e else None
    return {f:{k:t for k,t in e.items() if t is not None} for f,e in events.items()}


def chain(events, marker, resumed):
    values = [events.get(k) for k in (2,3,4,21)]
    if None in values:
        return dict(chain="missing")
    ts = [marker]+values+[resumed]
    if any(x>y for x,y in zip(ts,ts[1:])):
        return dict(chain="reversed")
    return dict(chain="ordered",**{k:(b-a)/MS for k,a,b in zip(
        ("ready","handoff","before_input","queue","after_input"),ts,ts[1:])})


def candidates(groups, done, following, omitted, batches):
    if omitted:
        raise ValueError("cannot account for omitted receipts")
    valid = {}
    for f,b in batches.items():
        status,v = metric(groups.get(f,()),done.get(f),b["packets"])
        if status=="ok":
            valid[f]=v
    cases,normal,unverified=set(),set(),set()
    for prior in valid:
        f=prior+1
        if prior not in following or not groups.get(f):
            continue
        nxt,started=following[prior]
        marker=done[prior][1]
        last=groups[prior][-1]
        r,k,s,_,_,o=groups[f][0]
        if (started<marker or nxt not in (prior,f) or not 0<k<=r or
                s!=(last[2]+1)%65536 or o!=last[5]+1):
            continue
        eligible = f in valid and batches[prior]["end"]<=batches[f]["start"]
        if started-max(k,marker)>=MS:
            (cases if eligible else unverified).add(f)
        elif eligible and k>=started:
            normal.add(f)
    return cases,normal,unverified,valid


def score(f, groups, done, following, batches, valid, client, shown, spans, begin, end):
    marker=done[f-1][1]
    resumed=following[f-1][1]
    first=groups[f][0][1]
    complete=done[f][1]
    latest=complete-valid[f]["critical"]
    e=client.get(f,{})
    visible=shown.get(f)
    row=dict(occupied=(resumed-marker)/MS,overlap=max(0,resumed-max(marker,first))/MS,
             latest_by_resume=int(latest<=resumed),all_overlap=max(0,resumed-max(marker,latest))/MS,
             last_to_complete=valid[f]["critical"]/MS,first_to_complete=(complete-first)/MS,
             receive_span=(latest-first)/MS,first_wait=(groups[f][0][0]-first)/MS,
             host_spacing=(batches[f]["start"]-batches[f-1]["start"])/MS,
             kernel_spacing=(first-groups[f-1][0][1])/MS,
             inside=int(begin<=first<=complete<=end),strict=int(valid[f]["strict"]),
             released=int(6 in e),discard=int(7 in e),visible=int(visible is not None),
             **chain(client.get(f-1,{}),marker,resumed))
    if first<=complete<=e.get(5,0):
        row["complete_to_output"]=(e[5]-complete)/MS
    if (row["inside"] and visible is not None and visible>=complete and
            not any(first<b and a<visible for a,b in spans)):
        row["first_to_show"]=(visible-first)/MS
        row["complete_to_show"]=(visible-complete)/MS
    return row


def replay(roots):
    counts,paired=[],[]
    for cohort,root in roots.items():
        for trial,link,folder,config in runs(cohort,root):
            host,=[p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv")]
            trace,=folder.glob("*-android-[0-9]*[0-9].csv")
            snapshot,=folder.glob("*-compositor.json")
            header,rows=read_trace(host)
            _,batches=observed(rows)
            meta,android=read_trace(trace)
            rid=meta["run_id"]
            if (not trace.stem.endswith("-"+rid) or snapshot.stem!="benchmark-"+rid+"-compositor"
                    or float(meta["requested_fps"])!=float(header["framerate"])):
                raise ValueError("archive mismatch")
            groups,done,following,omitted=load(trace.with_name(trace.stem+"-rx.bin"))
            cases,normal,excluded,valid=candidates(groups,done,following,omitted,batches)
            labels=dict(cohort=cohort,trial=trial,link=link,fps=meta["requested_fps"],
                        build=config["build"] if config else cohort,host_loss=header["loss"],
                        client_loss=meta["dropped"])
            matches=list(controls(cases,normal,batches))
            counts.append(dict(**labels,raw=len(cases)+len(excluded),verified=len(cases),
                               normal=len(normal),matched=sum(g is not None for _,g in matches)))
            if not cases:
                continue
            display=summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
            shown=display["matchedPresentations"] if display["presentation_layer_count"]==1 else {}
            client=stages(android)
            begin,end=(int(meta[k]) for k in ("benchmark_start_ns","benchmark_end_ns"))
            for index,(f,g) in enumerate(matches,1):
                result=dict(**labels,event=index,matched=int(g is not None))
                for name,i in (("case_",f),("control_",g)):
                    if i is not None:
                        fields=score(i,groups,done,following,batches,valid,client,shown,
                                     display["unobservedSpans"],begin,end)
                        result.update({name+k:v for k,v in fields.items()})
                paired.append(result)
    return counts,paired


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","outdir"):
        p.add_argument(k,type=Path)
    args=p.parse_args()
    counts,pairs=replay({k:getattr(args,k) for k in ("m410","m49","m49e")})
    fields=dict.fromkeys(k for r in pairs for k in r)
    save_csv(args.outdir/"overlap-sessions.csv",counts)
    save_csv(args.outdir/"overlap-pairs.csv",[fields|r for r in pairs])
