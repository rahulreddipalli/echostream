"""Build release-source queue and handoff fixtures with and without speculative-loss guard."""
import argparse
import csv
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[3] / "client/android_engine/app/src"
NATIVE = ROOT / "test/native"
COMMON = ROOT / "main/jni/moonlight-core/moonlight-common-c"
SRC = COMMON / "src"
RS = COMMON / "reedsolomon"


def run(cc, folder, harness, guard):
    target = folder / (harness + str(guard) + ".exe")
    sources = [NATIVE / (harness+".c"), SRC/"RtpVideoQueue.c", RS/"rs.c"]
    if harness == "echo_dep_replay":
        sources += [SRC / (s+".c") for s in ("ByteBuffer","VideoDepacketizer","LinkedBlockingQueue")]
    options = ["-DECHO_STRICT_IDR_GUARD=1"] if guard else []
    subprocess.run([cc,"-std=gnu11","-O2","-I",SRC,"-I",COMMON/"enet/include","-I",RS,
                    *options,*sources,"-o",target],check=True)
    result = subprocess.run([target],check=True,text=True,stdout=subprocess.PIPE)
    return list(csv.reader(result.stdout.splitlines()))


def compare(baseline, guarded):
    if len(baseline) != 264+1350+4 or len(guarded) != 264+1350+4:
        raise ValueError("incomplete handoff matrix")
    changed = set()
    blocks = set()
    for left, right in zip(baseline, guarded):
        if left[0] == "blocks":
            if left[:8] != right[:8]:
                raise ValueError("unmatched scenario")
            _,n,data,index,mode,direct,rfi,history = left[:8]
            if mode == "2" and rfi == "0" and history in ("0","2"):
                if left[8:] != ["18","0","0","0"] or right[8:] != ["30","0","0","0"]:
                    raise ValueError((left,right))
                blocks.add(tuple(left[:8]))
            elif left != right:
                raise ValueError((left,right))
            if mode in ("3","4","5") and rfi == "0" and right[8:] != ["18","0","1","3"]:
                raise ValueError(("unexpected strict loss response",right))
            continue
        if left == right:
            continue
        # Only the strict, reordered, seven-frame stream should differ.
        if (left[:2] != right[:2] or left[2] != right[2] or left[0] != "sequence" or
                left[3:] != ["0","2","1567","0","0"] or right[3:] != ["0","2","1234567","0","0"]):
            raise ValueError((left,right))
        changed.add(tuple(left[1:3]))
    if changed != {(fmt,direct) for fmt in ("1","256","4096") for direct in ("0","1")}:
        raise ValueError("unexpected strict-mode coverage")
    if len(blocks) != 81:
        raise ValueError("missing multi-block contrasts")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc",default="gcc")
    args = parser.parse_args()
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        old, new = (run(args.cc,folder,"echo_fec_replay",gate) for gate in (False,True))
        if len(old) != 14 or len(new) != 14:
            raise ValueError("incomplete queue matrix")
        for x,y in zip(old[1:],new[1:]):
            if x[:4] != y[:4] or x[6:] != y[6:] or int(y[4]) != 0:
                raise ValueError((x,y))
        compare(*(run(args.cc,folder,"echo_dep_replay",gate) for gate in (False,True)))
        print("Both builds passed 2106 queue, 48 short, 6 long, 216 loss, 1350 multi-block and 4 observer cases each.")


if __name__ == "__main__":
    main()
