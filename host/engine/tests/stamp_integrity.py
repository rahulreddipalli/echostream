"""EXR1 timestamp fidelity. Preserve acquisition order and exclude missing pairs."""
import argparse
from pathlib import Path

from fold_replay import runs,save_csv
from receive_report import HEADER,RECEIPT
from trace_report import read_trace


def inspect(path):
    packets = markers = invalid = read_back = repeated = skipped = reordered = 0
    valid = tied = back = micro = small = maximum = over50 = 0
    back_boundary = back_other = ties_read = 0
    previous = None
    with path.open("rb") as fp:
        raw = fp.read(HEADER.size)
        if len(raw) != HEADER.size:
            raise ValueError("missing receipt header")
        magic,count,omitted,size = HEADER.unpack(raw)
        if magic != b"EXR1" or size != RECEIPT.size or path.stat().st_size != HEADER.size + count*size:
            raise ValueError("bad receipt header")
        for chunk in iter(lambda:fp.read(8192*size),b""):
            for read,kernel,f,seq,n,_,_ in RECEIPT.iter_unpack(chunk):
                if not n:
                    markers += 1
                    continue
                packets += 1
                ok = 0 < kernel <= read
                invalid += not ok
                if previous:
                    r,k,i,s,prior_ok = previous
                    distance = (seq-s)&65535
                    read_back += read < r
                    ties_read += read == r
                    repeated += distance == 0
                    skipped += 1 < distance < 32768
                    reordered += distance >= 32768
                    if ok and prior_ok:
                        if distance == 1 and read >= r:
                            valid += 1
                            tied += kernel == k
                            if kernel < k:
                                delta = k-kernel
                                back += 1
                                back_boundary += i != f
                                micro += delta <= 1000
                                small += delta <= 10000
                                over50 += delta > 50000
                                maximum = max(maximum,delta)
                        else:
                            back_other += kernel < k
                previous = read,kernel,f,seq,ok
    return dict(omitted=omitted,packets=packets,markers=markers,invalid=invalid,
                read_back=read_back,read_ties=ties_read,repeat_seq=repeated,
                forward_skip=skipped,reordered_or_ambiguous=reordered,valid_pairs=valid,
                tied=tied,inversions=back,across_frames=back_boundary,le_1us=micro,
                le_10us=small,gt_50us=over50,max_ns=maximum if back else None,
                other_inversions=back_other)


def replay(roots):
    for cohort,root in roots.items():
        for trial,link,folder,config in runs(cohort,root):
            path, = folder.glob("*-rx.bin")
            trace, = folder.glob("*-android-[0-9]*[0-9].csv")
            meta,_ = read_trace(trace)
            if path.stem != trace.stem+"-rx" or not trace.stem.endswith("-"+meta["run_id"]):
                raise ValueError("mixed archive")
            yield dict(cohort=cohort,trial=trial,link=link,fps=meta["requested_fps"],
                       build=config["build"] if config else cohort,**inspect(path))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("m410","m49","m49e","output"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    save_csv(args.output,list(replay({k:getattr(args,k) for k in ("m410","m49","m49e")})))
