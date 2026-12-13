#!/usr/bin/env python3
"""
Builds Resources/dictionary.sqlite from open-source English<->Persian datasets:
1. VahidN/EnglishToPersianDictionaries (Apache-2.0) — EN->FA & modern FA->EN reverse index
2. Vuizur/Wiktionary-Dictionaries Persian-English (CC-BY-SA) — modern FA->EN, POS, romanization
3. lostact/hayyim-dictionary (Public Domain, Sulayman Hayyim) — rich FA->EN, POS, pronunciation
4. open-dict-data/ipa-dict (MIT) — en_US & fa IPA phonetics
"""

import bz2
import concurrent.futures
import gzip
import html
import json
import os
import re
import sqlite3
import struct
import urllib.parse
import urllib.request
import zipfile
import io

CACHE_DIR = os.path.join(os.path.dirname(__file__), "..", "work", "dict_cache")
OUT_DB = os.path.join(os.path.dirname(__file__), "..", "Resources", "dictionary.sqlite")

PERSIAN_CHAR_MAP = str.maketrans({
    "\u064a": "ی", "\u0649": "ی", "\u0626": "ی", "\u06cc": "ی",
    "\u0643": "ک", "\u06a9": "ک",
    "\u0629": "ه", "\u06c0": "ه", "\u06d5": "ه",
    "\u0624": "و",
    "\u0622": "ا", "\u0623": "ا", "\u0625": "ا", "\u0671": "ا",
})
DIACRITICS_RE = re.compile(r"[\u064b-\u065f\u0670\u0640\u200d\u200e\u200f]")
SPACES_RE = re.compile(r"\s+")
NON_WORD_RE = re.compile(r"[^\w\u0600-\u06ff]+", re.UNICODE)
PERSIAN_DETECT_RE = re.compile(r"[\u0600-\u06ff]")

PERSIAN_PHONETIC_MAP = str.maketrans({
    "ط": "ت",
    "ث": "س", "ص": "س",
    "ذ": "ز", "ض": "ز", "ظ": "ز",
    "غ": "ق",
    "ح": "ه",
    "ع": "ا",
    "ء": "",
})


def collapse_repeats(s: str) -> str:
    out = []
    prev = ""
    for ch in s:
        if ch != prev:
            out.append(ch)
            prev = ch
    return "".join(out)


def normalize_persian(text: str):
    s = text.strip().lower()
    s = s.replace("\u200c", " ")
    s = DIACRITICS_RE.sub("", s)
    s = s.translate(PERSIAN_CHAR_MAP)
    norm = SPACES_RE.sub(" ", s).strip()
    compact = NON_WORD_RE.sub("", norm).replace("_", "")
    phon = collapse_repeats(compact.translate(PERSIAN_PHONETIC_MAP))
    return norm, compact, phon


def normalize_english(text: str):
    s = text.strip().lower()
    s = s.replace("’", "'").replace("–", "-").replace("—", "-")
    norm = SPACES_RE.sub(" ", s).strip()
    compact = re.sub(r"[^a-z0-9]+", "", norm)
    p = re.sub(r"[^a-z]+", "", norm)
    if not p:
        return norm, compact, compact
    for prefix, repl in [("kn", "n"), ("wr", "r"), ("wh", "w"), ("ps", "s"), ("gn", "n")]:
        if p.startswith(prefix):
            p = repl + p[len(prefix):]
            break
    if p.endswith("mb"):
        p = p[:-1]
    for src, dst in [
        ("ght", "t"), ("ph", "f"), ("tion", "shn"), ("sion", "shn"),
        ("cian", "shn"), ("ture", "chr"), ("sch", "sk"), ("tch", "ch"),
        ("dge", "j"), ("dg", "j"), ("ck", "k"), ("qu", "kw"),
        ("ce", "se"), ("ci", "si"), ("cy", "sy"),
    ]:
        p = p.replace(src, dst)
    p = p.replace("sh", "1").replace("ch", "2")
    p = p.replace("c", "k").replace("x", "ks").replace("z", "s")
    p = p.replace("1", "sh").replace("2", "ch")
    if p:
        first = "a" if p[0] in "aeiouy" else p[0]
        rest = re.sub(r"[aeiouyh]", "", p[1:])
        phon = collapse_repeats(first + rest)
    else:
        phon = compact
    return norm, compact, phon


def fetch_cached(url: str, cache_name: str) -> bytes:
    os.makedirs(CACHE_DIR, exist_ok=True)
    path = os.path.join(CACHE_DIR, cache_name)
    if os.path.exists(path) and os.path.getsize(path) > 0:
        with open(path, "rb") as f:
            return f.read()
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    data = urllib.request.urlopen(req, timeout=45).read()
    with open(path, "wb") as f:
        f.write(data)
    return data


LETTERS = list("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
EN_DICTS = [
    ("essential-english-words", 1),
    ("generic-16", 1),
    ("generic-9", 2),
    ("generic-11", 2),
    ("computer", 2),
    ("it", 2),
    ("chat-slang", 2),
    ("idioms-1", 2),
    ("idioms-2", 2),
    ("idioms-3", 2),
    ("generic-12", 3),
]


def clean_meaning(m: str) -> str:
    m = html.unescape(m).replace("\u200c", "‌").strip()
    m = m.strip(" \t\r\n\u200c،,;؛.")
    m = SPACES_RE.sub(" ", m)
    return m


def load_ipa():
    en_ipa, fa_ipa = {}, {}
    raw_en = fetch_cached(
        "https://raw.githubusercontent.com/open-dict-data/ipa-dict/master/data/en_US.txt",
        "ipa_en_US.txt",
    ).decode("utf-8", errors="replace")
    for line in raw_en.splitlines():
        if "\t" in line:
            w, ipa = line.split("\t", 1)
            en_ipa.setdefault(w.strip().lower(), ipa.split(",")[0].strip())

    raw_fa = fetch_cached(
        "https://raw.githubusercontent.com/open-dict-data/ipa-dict/master/data/fa.txt",
        "ipa_fa.txt",
    ).decode("utf-8", errors="replace")
    for line in raw_fa.splitlines():
        if "\t" in line:
            w, ipa = line.split("\t", 1)
            norm_w, _, _ = normalize_persian(w)
            fa_ipa.setdefault(norm_w, ipa.split(",")[0].strip())
    return en_ipa, fa_ipa


def load_wordnet_en():
    """Loads Open English WordNet 2025 JSON (CC-BY 4.0) for EN->EN definitions, POS, and US IPA."""
    zip_bytes = fetch_cached(
        "https://github.com/globalwordnet/english-wordnet/releases/download/2025-edition/english-wordnet-2025-json.zip",
        "oewn_2025_json.zip",
    )
    zf = zipfile.ZipFile(io.BytesIO(zip_bytes))
    synsets = {}
    synset_examples = {}
    entry_files = []
    for name in zf.namelist():
        if not name.endswith(".json") or name == "frames.json":
            continue
        if name.startswith("entries-"):
            entry_files.append(name)
        else:
            data = json.loads(zf.read(name))
            for sid, sobj in data.items():
                defs = sobj.get("definition") or []
                if defs:
                    synsets[sid] = defs[0].strip()
                raw_exs = sobj.get("example") or []
                cleaned_exs = []
                for ex in raw_exs:
                    txt = ex.strip() if isinstance(ex, str) else (ex.get("text") or "").strip() if isinstance(ex, dict) else ""
                    if 12 <= len(txt) <= 130:
                        cleaned_exs.append(txt)
                if cleaned_exs:
                    synset_examples[sid] = cleaned_exs

    pos_labels = {"n": "noun", "v": "verb", "a": "adj", "s": "adj", "r": "adv"}
    short_pos = {"n": "n.", "v": "v.", "a": "adj.", "s": "adj.", "r": "adv."}
    wn_map = {}

    for ename in entry_files:
        edata = json.loads(zf.read(ename))
        for raw_word, pos_dict in edata.items():
            if not raw_word or len(raw_word) > 64 or not re.search(r"[A-Za-z]", raw_word):
                continue
            key = SPACES_RE.sub(" ", raw_word.lower())
            rec = wn_map.setdefault(
                key,
                {"word": raw_word, "pos": [], "ipa": "", "defs": [], "examples": [], "seen": set(), "seen_ex": set()},
            )
            word_pat = re.compile(rf"\b{re.escape(key)}\b", re.IGNORECASE) if len(key) >= 2 else None
            for pcode in ("n", "v", "a", "s", "r"):
                pblock = pos_dict.get(pcode)
                if not isinstance(pblock, dict):
                    continue
                plabel = pos_labels.get(pcode, "")
                if plabel and plabel not in rec["pos"]:
                    rec["pos"].append(plabel)
                if not rec["ipa"]:
                    for pr in pblock.get("pronunciation") or []:
                        val = (pr.get("value") or "").strip()
                        if val and (pr.get("variety") in (None, "US", "GB")):
                            rec["ipa"] = f"/{val.strip('/')}/"
                            if pr.get("variety") == "US":
                                break
                tag = short_pos.get(pcode, "")
                senses = pblock.get("sense") or []
                added_for_pos = 0
                for s in senses:
                    sid = s.get("synset", "")
                    if len(rec["examples"]) < 3:
                        for sent in (s.get("sent") or []):
                            st = sent.strip() if isinstance(sent, str) else ""
                            if 12 <= len(st) <= 130 and st.lower() not in rec["seen_ex"]:
                                rec["seen_ex"].add(st.lower())
                                rec["examples"].append(st)
                                if len(rec["examples"]) >= 3:
                                    break
                    if len(rec["examples"]) < 3 and word_pat is not None:
                        for ex in synset_examples.get(sid, ()):
                            if word_pat.search(ex) and ex.lower() not in rec["seen_ex"]:
                                rec["seen_ex"].add(ex.lower())
                                rec["examples"].append(ex)
                                if len(rec["examples"]) >= 3:
                                    break
                    if len(rec["defs"]) >= 6 or added_for_pos >= 3:
                        continue
                    dtext = synsets.get(sid)
                    if not dtext or len(dtext) > 220:
                        continue
                    dk = dtext.lower()
                    if dk not in rec["seen"]:
                        rec["seen"].add(dk)
                        rec["defs"].append(f"{tag}\t{dtext}" if tag else dtext)
                        added_for_pos += 1
    return wn_map


def collect_examples(en_keys, fa_keys, wn_en):
    """Collects bilingual Tatoeba EN<->FA sentence pairs + WordNet + Tatoeba natural examples."""
    pes_bz2 = fetch_cached(
        "https://downloads.tatoeba.org/exports/per_language/pes/pes_sentences.tsv.bz2",
        "tatoeba_pes.tsv.bz2",
    )
    links_bz2 = fetch_cached(
        "https://downloads.tatoeba.org/exports/per_language/pes/pes-eng_links.tsv.bz2",
        "tatoeba_pes_eng_links.tsv.bz2",
    )
    eng_bz2 = fetch_cached(
        "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2",
        "tatoeba_eng.tsv.bz2",
    )

    pes_map = {}
    for line in bz2.decompress(pes_bz2).decode("utf-8", errors="replace").splitlines():
        parts = line.split("\t")
        if len(parts) >= 3:
            pes_map[parts[0]] = parts[2].strip()

    eng_to_pes = {}
    linked_pes_ids = set()
    for line in bz2.decompress(links_bz2).decode("utf-8", errors="replace").splitlines():
        parts = line.split("\t")
        if len(parts) >= 2 and parts[0] in pes_map and parts[1] not in eng_to_pes:
            eng_to_pes[parts[1]] = pes_map[parts[0]]
            linked_pes_ids.add(parts[0])

    en_ex = {}
    en_seen = {}
    fa_ex = {}
    fa_seen = {}
    en_tok_re = re.compile(r"[a-z][a-z'-]{1,28}")
    fa_tok_re = re.compile(r"[\u0600-\u06FF]{2,28}")

    def add_ex(store, seen_store, key, primary, secondary=""):
        lst = store.setdefault(key, [])
        if len(lst) >= 3:
            return
        low = primary.lower()
        st = seen_store.setdefault(key, set())
        if low in st:
            return
        st.add(low)
        lst.append(f"{primary}\t{secondary}" if secondary else primary)

    # Seed WordNet examples first (we prepend bilingual pairs ahead if found)
    wn_seed = {}
    for k, wrec in wn_en.items():
        if k in en_keys and wrec.get("examples"):
            wn_seed[k] = wrec["examples"]

    fallback_en = {}
    with bz2.open(io.BytesIO(eng_bz2), "rt", encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            eid, en_s = parts[0], parts[2].strip()
            slen = len(en_s)
            if slen < 18 or slen > 115:
                continue
            low = en_s.lower()
            fa_s = eng_to_pes.get(eid, "")
            if fa_s and 6 <= len(fa_s) <= 135:
                for w in set(en_tok_re.findall(low)):
                    if w in en_keys and len(en_ex.get(w, ())) < 2:
                        add_ex(en_ex, en_seen, w, en_s, fa_s)
                norm_fa = SPACES_RE.sub(" ", DIACRITICS_RE.sub("", fa_s).translate(PERSIAN_CHAR_MAP)).strip()
                for fw in set(fa_tok_re.findall(norm_fa)):
                    if fw in fa_keys and len(fa_ex.get(fw, ())) < 2:
                        add_ex(fa_ex, fa_seen, fw, fa_s, en_s)
            elif 22 <= slen <= 105:
                has_tom = ("tom " in low or "mary " in low or low.endswith(" tom.") or low.endswith(" mary."))
                for w in set(en_tok_re.findall(low)):
                    if w not in en_keys:
                        continue
                    cur = en_ex.get(w)
                    if cur and len(cur) >= 2:
                        continue
                    if has_tom:
                        if w not in fallback_en and w not in wn_seed:
                            fallback_en[w] = en_s
                    else:
                        if w in wn_seed and not cur:
                            for wex in wn_seed[w][:2]:
                                add_ex(en_ex, en_seen, w, wex)
                        add_ex(en_ex, en_seen, w, en_s)

    for k, wlist in wn_seed.items():
        for wex in wlist:
            add_ex(en_ex, en_seen, k, wex)

    for k, fb in fallback_en.items():
        if not en_ex.get(k):
            add_ex(en_ex, en_seen, k, fb)

    for pid, fa_s in pes_map.items():
        if pid in linked_pes_ids or not (16 <= len(fa_s) <= 110):
            continue
        norm_fa = SPACES_RE.sub(" ", DIACRITICS_RE.sub("", fa_s).translate(PERSIAN_CHAR_MAP)).strip()
        for fw in set(fa_tok_re.findall(norm_fa)):
            if fw in fa_keys and len(fa_ex.get(fw, ())) < 2:
                add_ex(fa_ex, fa_seen, fw, fa_s)

    return en_ex, fa_ex


def download_vahid_files():
    tasks = []
    for sub, tier in EN_DICTS:
        for ch in LETTERS:
            url = f"https://raw.githubusercontent.com/VahidN/EnglishToPersianDictionaries/master/Dictionaries/{sub}/{ch}.json"
            cache_name = f"vahid_{sub}_{ch}.json"
            tasks.append((sub, tier, ch, url, cache_name))

    results = []
    def worker(item):
        sub, tier, ch, url, cache_name = item
        try:
            data = fetch_cached(url, cache_name)
            return (sub, tier, json.loads(data.decode("utf-8-sig")).get("Words", []))
        except Exception:
            return (sub, tier, [])

    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as ex:
        for res in ex.map(worker, tasks):
            results.append(res)
    return results


def build():
    print("1/6 Loading IPA & Open English WordNet 2025 (EN->EN)...")
    en_ipa, fa_ipa = load_ipa()
    wn_en = load_wordnet_en()
    print(f"   Open English WordNet entries: {len(wn_en):,}")
    system_en_words = set()
    if os.path.exists("/usr/share/dict/words"):
        with open("/usr/share/dict/words", encoding="utf-8", errors="ignore") as wf:
            for line in wf:
                w = line.strip().lower()
                if w:
                    system_en_words.add(w)
                    if w.endswith("s"):
                        system_en_words.add(w)

    print("2/5 Downloading & parsing VahidN English->Persian dictionaries...")
    en_entries = {}  # key: lower headword -> {word, tier, meanings: list, seen: set}
    fa_reverse = {}  # key: norm persian -> {word, tier, meanings: list, seen: set}

    vahid_batches = download_vahid_files()
    # Process in priority order
    tier_order = {sub: idx for idx, (sub, _) in enumerate(EN_DICTS)}
    vahid_batches.sort(key=lambda x: tier_order[x[0]])

    for sub, tier, words in vahid_batches:
        is_core = tier <= 2 and not sub.startswith("idioms")
        allow_neologisms = sub in ("computer", "it", "chat-slang", "essential-english-words")
        for item in words:
            ew = (item.get("EnglishWord") or "").strip()
            ew = re.sub(r"\s+\d+$", "", ew).strip()
            if not ew or len(ew) > 64 or not re.search(r"[A-Za-z]", ew):
                continue
            key = SPACES_RE.sub(" ", ew.lower())
            if (
                not allow_neologisms
                and system_en_words
                and re.fullmatch(r"[a-z]{5,}", key)
                and key not in system_en_words
                and key not in en_ipa
                and (not key.endswith("s") or key[:-1] not in system_en_words)
                and (not key.endswith("ed") or key[:-2] not in system_en_words)
                and (not key.endswith("ing") or key[:-3] not in system_en_words)
            ):
                continue
            rec = en_entries.get(key)
            if rec is None:
                rec = {"word": ew, "tier": tier, "meanings": [], "seen": set()}
                en_entries[key] = rec
            elif tier < rec["tier"]:
                rec["tier"] = tier

            for raw_m in item.get("Meanings") or []:
                cm = clean_meaning(raw_m)
                if not cm or len(cm) > 180:
                    continue
                norm_m, _, _ = normalize_persian(cm)
                if norm_m and norm_m not in rec["seen"] and len(rec["meanings"]) < 12:
                    rec["seen"].add(norm_m)
                    rec["meanings"].append(cm)

                # Populate clean modern reverse FA->EN for core vocabulary
                if is_core and PERSIAN_DETECT_RE.search(cm) and len(ew) <= 32:
                    parts = [p.strip() for p in re.split(r"[،,;؛/]+", cm) if p.strip()]
                    for p in parts[:3]:
                        if ":" in p or "(" in p or len(p) > 35 or len(p) < 2:
                            continue
                        np_norm, np_comp, _ = normalize_persian(p)
                        if not np_comp or re.search(r"[a-zA-Z0-9]", np_comp):
                            continue
                        frec = fa_reverse.get(np_norm)
                        if frec is None:
                            frec = {"word": p, "tier": tier + 1, "candidates": {}}
                            fa_reverse[np_norm] = frec
                        score = (tier, 1 if " " in ew else 0, len(ew), key)
                        prev = frec["candidates"].get(key)
                        if prev is None or score < prev[0]:
                            frec["candidates"][key] = (score, ew)

    print(f"   EN->FA headwords: {len(en_entries):,} | Reverse modern FA->EN: {len(fa_reverse):,}")

    print("3/5 Downloading & parsing Persian->English Wiktionary & Hayyim...")
    fa_entries = {}  # norm -> {word, pron, pos, tier, meanings, seen}

    wik_raw = fetch_cached(
        "https://raw.githubusercontent.com/Vuizur/Wiktionary-Dictionaries/master/Persian-English%20Wiktionary%20dictionary.tsv",
        "wiktionary_fa_en.tsv",
    ).decode("utf-8", errors="replace")

    for line in wik_raw.splitlines():
        if "\t" not in line:
            continue
        forms_str, body = line.split("\t", 1)
        forms = [f.strip() for f in forms_str.split("|") if f.strip()]
        fa_forms = [f for f in forms if PERSIAN_DETECT_RE.search(f)]
        lat_forms = [f for f in forms if not PERSIAN_DETECT_RE.search(f) and re.search(r"[a-zA-Zâêîôûšžčğ]", f)]
        if not fa_forms:
            continue
        pos_match = re.search(r"<i>([^<]+)</i>", body)
        pos = pos_match.group(1).strip() if pos_match else ""
        if pos in ("symbol", "punct", "character"):
            continue
        lis = [clean_meaning(re.sub(r"<[^>]+>", "", m)) for m in re.findall(r"<li>(.*?)</li>", body)]
        lis = [x for x in lis if x and len(x) <= 200 and not x.startswith("Used other than figuratively")]
        if not lis:
            continue
        pron = lat_forms[0] if lat_forms else ""
        primary = fa_forms[0]
        for idx_f, fw in enumerate(fa_forms[:2]):
            n_fa, c_fa, _ = normalize_persian(fw)
            if not c_fa:
                continue
            rec = fa_entries.setdefault(n_fa, {
                "word": fw if idx_f == 0 else primary,
                "pron": pron,
                "pos": pos,
                "tier": 1,
                "meanings": [],
                "seen": set(),
            })
            if not rec["pron"] and pron:
                rec["pron"] = pron
            if not rec["pos"] and pos:
                rec["pos"] = pos
            for item_m in lis[:8]:
                lk = item_m.lower()
                if lk not in rec["seen"] and len(rec["meanings"]) < 12:
                    rec["seen"].add(lk)
                    rec["meanings"].append(item_m)

    # Hayyim StarDict
    idx_bytes = fetch_cached(
        "https://raw.githubusercontent.com/lostact/hayyim-dictionary/master/hayyim-star-fixed.idx",
        "hayyim.idx",
    )
    dz_bytes = gzip.decompress(fetch_cached(
        "https://raw.githubusercontent.com/lostact/hayyim-dictionary/master/hayyim-star-fixed.dict.dz",
        "hayyim.dict.dz",
    ))
    pos_ptr = 0
    hayyim_pos_re = re.compile(
        r"^(?:\(([^)]{1,40})\)\s*)?(Noun|Adjective|Adverb|Verb|Transitive verb|Intransitive verb|Preposition|Conjunction|Interjection)\b\.?\s*(.*)$",
        re.IGNORECASE | re.DOTALL,
    )
    while pos_ptr < len(idx_bytes):
        end = idx_bytes.index(b"\x00", pos_ptr)
        hw = idx_bytes[pos_ptr:end].decode("utf-8", errors="replace").strip()
        offset, size = struct.unpack(">II", idx_bytes[end + 1 : end + 9])
        pos_ptr = end + 9
        raw_def = dz_bytes[offset : offset + size].decode("utf-8", errors="replace").strip()
        if not hw or not raw_def or not PERSIAN_DETECT_RE.search(hw):
            continue
        raw_def = SPACES_RE.sub(" ", raw_def)
        pron, pos_tag, rest = "", "", raw_def
        m = hayyim_pos_re.match(raw_def)
        if m:
            pron = (m.group(1) or "").strip()
            pos_tag = (m.group(2) or "").strip().lower()
            rest = (m.group(3) or "").strip()
        elif raw_def.startswith("(") and ")" in raw_def[:40]:
            close_i = raw_def.index(")")
            pron = raw_def[1:close_i].strip()
            rest = raw_def[close_i + 1 :].strip()

        # Trim editorial brackets, etymology abbreviations, and sub-entries
        if pron.startswith(("-", "—", "–")):
            pron = ""
        else:
            pron = pron.strip()
        rest = re.sub(r"\[[^\]]*\]", " ", rest)
        rest = re.sub(r"^(?:[APTFEG]\.?\s+)+(?=[A-Z])", "", rest).strip()
        rest = re.split(r"\b(?:Syn|Ant| Compare |Ex\.)\b", rest)[0].strip()
        senses = []
        for raw_s in re.split(r"[.;]\s+|\n+", rest):
            cs = clean_meaning(raw_s)
            if not cs or PERSIAN_DETECT_RE.search(cs):
                continue
            cs = re.sub(r"^(?:\d+\s*[-.)]?\s*)", "", cs).strip()
            if 1 < len(cs) <= 140 and re.search(r"[A-Za-z]{2,}", cs):
                senses.append(cs)
        if not senses:
            continue
        n_fa, c_fa, _ = normalize_persian(hw)
        if not c_fa:
            continue
        rec = fa_entries.setdefault(n_fa, {
            "word": hw,
            "pron": pron,
            "pos": pos_tag,
            "tier": 2,
            "meanings": [],
            "seen": set(),
        })
        if not rec["pron"] and pron:
            rec["pron"] = pron
        if not rec["pos"] and pos_tag:
            rec["pos"] = pos_tag
        for s in senses[:6]:
            lk = s.lower()
            if lk not in rec["seen"] and len(rec["meanings"]) < 10:
                rec["seen"].add(lk)
                rec["meanings"].append(s)

    # Merge modern reverse FA->EN entries (curated Wiktionary/Hayyim senses stay first!)
    for n_fa, rrec in fa_reverse.items():
        ranked = [ew for _, ew in sorted(rrec["candidates"].values(), key=lambda x: x[0])][:8]
        if not ranked:
            continue
        rec = fa_entries.get(n_fa)
        if rec is None:
            fa_entries[n_fa] = {
                "word": rrec["word"],
                "pron": fa_ipa.get(n_fa, ""),
                "pos": "",
                "tier": rrec["tier"],
                "meanings": ranked,
                "seen": set(x.lower() for x in ranked),
            }
        else:
            existing_lower = rec["seen"]
            for m_en in ranked[:5]:
                if m_en.lower() not in existing_lower and len(rec["meanings"]) < 10:
                    existing_lower.add(m_en.lower())
                    rec["meanings"].append(m_en)

    print(f"   Total FA->EN headwords: {len(fa_entries):,}")

    # Merge WordNet-only English headwords so EN->EN works even for words not in EN->FA
    for key, wrec in wn_en.items():
        if key not in en_entries and wrec["defs"]:
            en_entries[key] = {
                "word": wrec["word"],
                "tier": 2,
                "meanings": [],
                "seen": set(),
            }

    print("4/6 Collecting example sentences (Tatoeba EN<->FA + WordNet 2025)...")
    en_examples, fa_examples = collect_examples(set(en_entries.keys()), set(fa_entries.keys()), wn_en)
    print(f"   Entries with examples — EN: {len(en_examples):,} | FA: {len(fa_examples):,}")

    print("5/6 Writing SQLite database & FTS5 trigram index...")
    os.makedirs(os.path.dirname(OUT_DB), exist_ok=True)
    if os.path.exists(OUT_DB):
        os.remove(OUT_DB)

    con = sqlite3.connect(OUT_DB)
    con.execute("PRAGMA journal_mode = OFF;")
    con.execute("PRAGMA synchronous = OFF;")
    con.execute("PRAGMA page_size = 4096;")
    con.execute("""
        CREATE TABLE entries (
            id INTEGER PRIMARY KEY,
            dir TEXT NOT NULL,
            word TEXT NOT NULL,
            norm TEXT NOT NULL,
            compact TEXT NOT NULL,
            phonetic TEXT NOT NULL,
            pron TEXT NOT NULL,
            pos TEXT NOT NULL,
            tier INTEGER NOT NULL,
            meanings TEXT NOT NULL,
            en_defs TEXT NOT NULL,
            examples TEXT NOT NULL
        );
    """)
    con.execute("""
        CREATE VIRTUAL TABLE entries_trigram USING fts5(
            compact,
            dir UNINDEXED,
            content='entries',
            content_rowid='id',
            tokenize='trigram',
            detail='none'
        );
    """)

    rows = []
    row_id = 0
    for key, rec in en_entries.items():
        wrec = wn_en.get(key)
        en_defs = wrec["defs"] if wrec else []
        if not rec["meanings"] and not en_defs:
            continue
        norm, compact, phon = normalize_english(rec["word"])
        if not compact:
            continue
        row_id += 1
        pron = en_ipa.get(key, "") or (wrec["ipa"] if wrec else "")
        pos_str = " · ".join(wrec["pos"][:3]) if wrec and wrec["pos"] else ""
        ex_list = en_examples.get(key, [])
        rows.append((
            row_id, "en", rec["word"], norm, compact, phon,
            pron, pos_str, rec["tier"], "\n".join(rec["meanings"]), "\n".join(en_defs), "\n".join(ex_list)
        ))

    seen_fa_words = set()
    for n_fa, rec in fa_entries.items():
        if not rec["meanings"]:
            continue
        norm, compact, phon = normalize_persian(rec["word"])
        if not compact or norm in seen_fa_words:
            continue
        seen_fa_words.add(norm)
        row_id += 1
        pron = rec["pron"] or fa_ipa.get(norm, "")
        ex_list = fa_examples.get(norm) or fa_examples.get(n_fa) or []
        rows.append((
            row_id, "fa", rec["word"], norm, compact, phon,
            pron, rec["pos"], rec["tier"], "\n".join(rec["meanings"]), "", "\n".join(ex_list)
        ))

    con.executemany(
        "INSERT INTO entries (id, dir, word, norm, compact, phonetic, pron, pos, tier, meanings, en_defs, examples) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
        rows,
    )
    con.execute("INSERT INTO entries_trigram(entries_trigram) VALUES('rebuild');")
    con.execute("CREATE INDEX idx_entries_dir_compact ON entries(dir, compact, tier);")
    con.execute("CREATE INDEX idx_entries_dir_phonetic ON entries(dir, phonetic, tier);")
    con.commit()
    print("5/5 Optimizing & vacuuming SQLite database...")
    con.execute("INSERT INTO entries_trigram(entries_trigram) VALUES('optimize');")
    con.execute("ANALYZE;")
    con.commit()
    con.isolation_level = None
    con.execute("VACUUM;")
    con.close()
    size_mb = os.path.getsize(OUT_DB) / (1024 * 1024)
    print(f"Done! Created {OUT_DB} ({size_mb:.1f} MB) with {len(rows):,} total entries.")


if __name__ == "__main__":
    build()

