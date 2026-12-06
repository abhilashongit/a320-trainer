"""Group B verdicts from the captured lower ECAM pages."""
import json, collections
R = [json.loads(l) for l in open("/home/claude/qa/b/records.jsonl")]
by = {(r["phase"], r["page"]): r for r in R}
PAGE = {"ENG": 0, "BLEED": 1, "PRESS": 2, "ELEC": 3, "HYD": 4, "FUEL": 5, "APU": 6, "COND": 7, "DOOR/OXY": 8, "WHEEL": 9, "F/CTL": 10, "STATUS": 12}
TITLE = {"ENG": "ENGINE", "BLEED": "BLEED", "PRESS": "CAB PRESS", "ELEC": "ELEC", "HYD": "HYD", "FUEL": "FUEL", "APU": "APU",
         "COND": "COND", "DOOR/OXY": "DOOR/OXY", "WHEEL": "WHEEL", "F/CTL": "F/CTL", "STATUS": "STATUS"}
# automatic page the FCOM (DSC-31-40) calls for at each capture
AUTO = {"P02": 8, "P04": 8, "P05": 8, "P06": 0, "S1": 0, "S2": 0, "S3": 0, "S4": 0, "S5": 0, "P07": 0, "P08": 0,
        "P09": 9, "P10a": 9, "P10b": 9, "P11": 9, "P12": 9, "P13": 9, "P14": 8, "P15": 8, "P16": 0}
CAP = {"P10": ["P10a", "P10b"]}

def toks(r): return [t for t in r["text"] if t[1] < 650]
def has(r, word): return any(t[2] == word for t in toks(r))
def xx(r): return [t for t in toks(r) if t[2] == "XX" and "Amber" in t[3]]
def eng_vals(r):
    """F.USED, OIL QT shown on the ENG page for engines 1 and 2 (left and right columns)"""
    t = toks(r)
    fu = [x for x in t if 80 <= x[1] <= 100 and x[2].isdigit()]
    return {"fused": [int(x[2]) for x in sorted(fu)]}

def verdict(phase, page):
    caps = CAP.get(phase, [phase])
    notes, ok = [], True
    for cap in caps:
        r = by.get((cap, f"ECAM_SD@{PAGE[page]}"))
        main = by.get((cap, "ECAM_SD"))
        if not r:
            return "NOT RUN", "no capture"
        if phase in ("P00", "P01"):
            if r["text"]: ok = False; notes.append("display should be off")
            else: notes.append("display off as expected")
            continue
        if not has(r, TITLE[page]) and not any(TITLE[page] in t[2] for t in toks(r)):
            ok = False; notes.append("page not drawn")
        bad = xx(r)
        if bad:
            allowed = page == "ENG" and phase in ("P00", "P01")
            if not allowed:
                ok = False; notes.append(f"{len(bad)} amber XX on the page")
        if cap in AUTO and PAGE[page] == AUTO[cap]:
            shown = main["show"]
            if shown != AUTO[cap]:
                ok = False; notes.append(f"automatic page is {shown}, expected {AUTO[cap]}")
            else:
                notes.append("comes up by itself as expected")
    if page == "ENG":
        r = by[(CAP.get(phase, [phase])[-1], "ECAM_SD@0")]
        if phase == "S2" and not (has(r, "A") or has(r, "B")): ok = False; notes.append("no igniter shown")
        if phase in ("P09", "P10", "P11") and (has(r, "A") or has(r, "B")): ok = False; notes.append("igniter still shown")
        if phase == "P10":
            a, b = eng_vals(by[("P10a", "ECAM_SD@0")])["fused"], eng_vals(by[("P10b", "ECAM_SD@0")])["fused"]
            if a == b: ok = False; notes.append(f"F.USED did not move in 60 s ({a})")
            else: notes.append(f"F.USED moves {a} -> {b}")
        if phase == "P15" and xx(r): ok = False; notes.append("values lost after shutdown (FADEC)")
        if phase == "P16":
            f = eng_vals(r)["fused"]
            if not f or f[-1] != 0: ok = False; notes.append(f"F.USED of the restarted engine not reset ({f})")
    if page == "FUEL" and phase in ("P07", "P08", "P09", "P10", "P11"):
        r = by[(CAP.get(phase, [phase])[-1], "ECAM_SD@5")]
    return ("PASS" if ok else "FAIL"), "; ".join(dict.fromkeys(notes))

if __name__ == "__main__":
    rows = [r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("V-")]
    out = {}
    for row in rows:
        phase = row["Phase / step"].split(" ")[0]
        page = row["Scenario"].split(": ")[-1].replace(" page", "")
        out[row["ID"]] = verdict(phase, page)
    json.dump(out, open("/home/claude/qa/group_b.json", "w"), indent=0)
    print(collections.Counter(v[0] for v in out.values()))
    for k, v in out.items():
        if v[0] != "PASS": print(k, v)
