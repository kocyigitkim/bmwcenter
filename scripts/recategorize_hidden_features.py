#!/usr/bin/env python3
"""Moves fields out of 'Diğer' in the hidden-feature catalog by ordered name rules. Only 'Diğer' fields are touched."""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "macos"
SRC = ROOT / "docs/gizli-ozellikler-katalog.json"
OUT = [SRC, ROOT / "BMWWorkshop/Resources/gizli-ozellikler-katalog.json"]
NEW = {"Camlar & Sunroof": "Windows & Sunroof", "Alarm & Güvenlik": "Alarm & Security",
       "Silecek & Yıkama": "Wipers & Washers", "Teknik (dahili)": "Technical (internal)"}

# (category, regex on name, optional ecu) ; first match wins
RULES = [
    ("Teknik (dahili)", r"^(ComAdapterPdu|DemDtcInhibition|ECUMA_|Entwickler_|STROM_|Sampling_|Echo|Quiet_|SWITCH_DIAG|SWITCHBOARD_|KAN_|ABSCH_|DERATING|DERA_|EM_|I_O[PV]_|V_MAX_TIEFTEMP|TCI_30F|TCM_30B|SCD_)", None),
    ("Teknik (dahili)", r"^(Min|Max)_", "FZD"),
    ("Alarm & Güvenlik", r"^(Doppler_|CRASH_|PRECRASH_)|ALARM|DWA_|QUITTIERUNG|SCHAERFEN", None),
    ("Silecek & Yıkama", r"^WW_|WISCH|WASCH|SPRITZ", None),
    ("Camlar & Sunroof", r"^(FH_|SHD_)|SCHIEBEDACH|SUNROOF", None),
    ("Direksiyon & Şasi", r"^C_.*(HBA|BREMS|BLC|ACHS|STABILISIERUNG|FEDER)", None),
    ("Kilit & Konfor", r"^CAH_", None),
    ("Aydınlatma", r"^(MAPPING_|SL_|BL_|BFD_|NSL_|RFS_|FRA_|KZL_|AL_|LUT_|LWR_|AHL_|AMBIENTE_|DIMMUNG_|BLK_|DL_|KL_)|TAGFAHRL|FERNL|ABBL|STANDL|BLINK|NEBEL|BREMSL|RUECKFAHRL|KENNZEICHENL|SIDEMARKER|FLC_|TFL", None),
]

def rule(f):
    for cat, rx, ecu in RULES:
        if (ecu is None or f["ecu"] == ecu) and re.search(rx, f["name"], re.I if cat != "Teknik (dahili)" and not rx.startswith("^(Min") else 0):
            return cat

def main():
    d = json.loads(SRC.read_text())
    cats = d["categories"]
    before = {k: len(v["features"]) for k, v in cats.items()}
    keep = []
    for f in cats["Diğer"]["features"]:
        c = rule(f)
        if c:
            cats.setdefault(c, {"name_en": NEW.get(c, c), "count": 0, "features": []})["features"].append(f)
        else:
            keep.append(f)
    cats["Diğer"]["features"] = keep
    for v in cats.values(): v["count"] = len(v["features"])
    for k in sorted(set(before) | set(cats)):
        print(f"{k}: {before.get(k, 0)} -> {len(cats[k]['features'])}")
    text = json.dumps(d, ensure_ascii=False, indent=1)
    for p in OUT: p.write_text(text + ("\n" if SRC.read_text().endswith("\n") else ""))

if __name__ == "__main__": main()
