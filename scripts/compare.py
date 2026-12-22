"""Trial: each reading on the phone beside Linux's of the same sample. Usage: compare.py <Linux's lines> <the phone's>"""
import json, re, sys


def reads(path):
    for line in open(path, encoding="utf-8"):
        if (m := re.search(r'\{.*"read":.*\}\s*$', line)) and '"answer"' not in line:
            try:
                yield line[:m.start()].strip(), json.loads(m[0])
            except ValueError:
                print("not whole:", line[:200])


linux, different = {r["read"]: r for _, r in reads(sys.argv[1])}, 0
for where, r in reads(sys.argv[2]):
    if not r["ok"]:
        print(f"NOT READ   {where} {r['read']} {r['how']}: {r['why'][:120]}")
        continue
    same = all(r[k] == linux[r["read"]][k] for k in ("sha256", "size", "counts", "importer"))
    different += not same
    print(f"{'the same' if same else 'DIFFERENT'}   {where} {r['read']} {r['how']}: {r['ms']} ms, peak {r['peak_kb'] // 1024} MB")
sys.exit(different > 0)
