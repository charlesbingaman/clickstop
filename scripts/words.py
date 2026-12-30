#!/usr/bin/env python3
"""Every text of the app that people see, and whether each language has it.

  scripts/words.py            says what is missing or wrong, and fails if anything is
  scripts/words.py --missing de   prints the English texts that German still needs, as JSON
  scripts/words.py --missing de Help   the same for the manual and the tour

A text is written in the code in English, inside loc("…") or right in a control of SwiftUI, as in Text("…"). The translations are in
Resources/<language>.lproj/Localizable.strings, found by the English text, with %@ for each value in it. The manual and the guided tour are
in Help.strings beside it, found by the whole English title, sentence or paragraph, as `Block.read` takes the pages apart."""
import glob, json, os, re, sys

LANGUAGES = ["de", "fr", "es", "it", "ja"]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTROLS = r'(?:Text|Button|tab|Label|Toggle|Section|Picker|Menu|LabeledContent|TextField|SecureField|Link|CommandMenu|Stepper|Slider|DisclosureGroup|ContentUnavailableView|Window|WindowGroup|ProgressView|Gauge|GroupBox|\.help|\.accessibilityLabel|\.accessibilityHint|\.accessibilityValue|\.navigationTitle|\.navigationSubtitle|\.alert|\.confirmationDialog|\.accessibilityAction\(named:|\.badge|prompt:)\(?\s*'
ESCAPES = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}


def literals(s):
    """Every text literal of Swift, as (start, end, parts). A part is a text, or a tuple with the code of a value."""
    found = []

    def text(i):
        start, wide = i, s.startswith('"""', i)
        i += 3 if wide else 1
        parts, now = [], ""
        while True:
            if s.startswith('"""' if wide else '"', i):
                i += 3 if wide else 1
                break
            if s[i] == "\\":
                if s[i + 1] == "(":
                    end = code(i + 2, True)
                    parts += [now, (s[i + 2:end - 1],)]
                    now, i = "", end
                    continue
                if s[i + 1] == "u":
                    end = s.index("}", i)
                    now += chr(int(s[i + 3:end], 16))
                    i = end + 1
                    continue
                now += ESCAPES.get(s[i + 1], "")
                i += 2
                continue
            now += s[i]
            i += 1
        found.append((start, i, parts + [now]))
        return i

    def code(i, inside=False):
        depth = 0
        while i < len(s):
            if s.startswith("//", i):
                i = s.find("\n", i) % (len(s) + 1)
            elif s.startswith("/*", i):
                i = s.index("*/", i) + 2
            elif raw := re.compile(r'(#+)("""|"|/)').match(s, i):
                i = s.index(raw[2] + raw[1], raw.end()) + len(raw[0])
            elif s[i] == "/" and re.search(r"[(,=:]\s*$", s[max(0, i - 20):i]) and (pattern := re.compile(r"/[^\s/*](?:[^/\\\n]|\\.)*/").match(s, i)):
                i = pattern.end()
            elif s[i] == '"':
                i = text(i)
            elif inside and s[i] == ")" and depth == 0:
                return i + 1
            else:
                depth += (s[i] == "(") - (s[i] == ")")
                i += 1
        return i

    code(0)
    return sorted(found, key=lambda each: each[0])


def key(parts):
    if len(parts) == 1:
        return parts[0]
    return "".join("%@" if isinstance(part, tuple) else part.replace("%", "%%") for part in parts)


def is_text(name):
    return re.search(r"[A-Za-z]{2}", name) and not re.fullmatch(r"[a-z]+[A-Za-z0-9.]*", name)


def wanted():
    """Each English text, and the places where it is."""
    keys = {}

    def add(name, place):
        if name:
            keys.setdefault(name, []).append(place)

    for path in sorted(glob.glob(f"{root}/Sources/**/*.swift", recursive=True)):
        s, name = open(path, encoding="utf-8").read(), os.path.relpath(path, f"{root}/Sources")
        if name.startswith(("Words/", "ClientPage/", "Automation/", "CameraSimulator/")):
            continue
        try:
            all_texts = literals(s)
        except (IndexError, ValueError):
            sys.exit(f"{path} cannot be read")
        for start, end, parts in all_texts:
            line = s[s.rfind("\n", 0, start) + 1:start]
            place = f"{name}:{s.count(chr(10), 0, start) + 1}"
            if re.search(r"\bloc\($", line):
                context = re.match(r',\s*"([^"]+)"\)', s[end:])
                add(key(parts) + (f"|{context[1]}" if context else ""), place)
            elif re.search(r"\bloc\(key: $", line):
                if len(parts) == 1:
                    add(parts[0], place)
            elif len(parts) == 1 and is_text(parts[0]):
                if re.search(CONTROLS + "$", line) and "Clickstop/" in name and not re.search(r"\bverbatim: $", line):
                    add(parts[0], place)
                # The raw values of a choice are its names, and are shown through loc(key:).
                elif re.search(r"^\s*(?:public |private )?(?:enum [^{]*\{ )?case (?:\w+(?: = \"[^\"]*\")?, )*\w+ = $", line) and re.match(r"[A-Z0-9]", parts[0]) and name.split("/")[0] in SHOWN:
                    add(parts[0], place)
    for name, pattern in TABLES:
        s = open(f"{root}/Sources/{name}", encoding="utf-8").read()
        for match in re.finditer(pattern, s, re.M):
            for each in match.groups():
                if each and re.search(r"[A-Za-z]{2}", each):
                    add(re.sub(r"\\u\{(\w+)\}", lambda code: chr(int(code[1], 16)), each), name)
    for each in MORE:
        add(each, "scripts/words.py")
    for each in NAMES:
        keys.pop(each, None)
    return keys


def wanted_help():
    """Each English text of the manual and the tour, in the usual build and in the one for the App Store, which has no Sony cameras."""
    keys = {}

    def add(name, place):
        if name.strip():
            keys.setdefault(name.strip(), []).append(place)

    def plain(parts, sony):
        whole = ""
        for part in parts:
            if isinstance(part, tuple):
                if not part[0].startswith("hasSony ? "):
                    sys.exit(f"scripts/words.py does not know \\({part[0]}) in the manual")
                part = literals(part[0])[0 if sony else -1][2][0]
            whole += part
        return whole

    def page(text, place):
        """The same rules as in Block.read: lines that belong together are one text."""
        pieces, is_open = [], False
        for line in (each.strip() for each in text.split("\n")):
            anew = re.match(r"(## |- |> |@ |! |\$ |\d+\. )", line)
            if not line:
                is_open = False
            elif is_open and not anew:
                pieces[-1] += " " + line
            else:
                pieces.append(line)
                is_open = not line.startswith("## ")
        for piece in pieces:
            if piece.startswith("@ "):
                for each in piece[2:].split("|", 2)[1:]:
                    add(each, place)
            elif not piece.startswith(("! ", "$ ")):
                add(re.sub(r"^(## |- |> |\d+\. )", "", piece), place)

    for path in sorted(glob.glob(f"{root}/Sources/Manual/**/*.swift", recursive=True)):
        s, name = open(path, encoding="utf-8").read(), os.path.relpath(path, f"{root}/Sources")
        all_texts = literals(s)
        for index, (start, _, parts) in enumerate(all_texts):
            line, place = s[s.rfind("\n", 0, start) + 1:start], f"{name}:{s.count(chr(10), 0, start) + 1}"
            after = [each[2] for each in all_texts[index + 1:index + 4]]
            if line.endswith("loc(help: ") or name.endswith("TourSteps.swift") and re.search(r"case \.\w+: \($", line):
                add(parts[0], place)
            elif len(parts) > 1:
                continue
            elif line.endswith("Article("):
                add(after[0][0], place)
                add(after[2][0], place)
                text = next(each for each in all_texts[index:] if s.startswith('"""', each[0]))
                for sony in (True, False):
                    page(plain(text[2], sony), place)
            elif line.endswith("TourStep("):
                add(after[0][0], place)
                add(after[1][0], place)
            elif line.endswith("TourChapter("):
                add(after[0][0], place)
                add(after[2][0], place)
    return keys


# Modules whose choices are shown under their raw values.
SHOWN = {"Clickstop", "Assist", "Cameras", "Ingest", "Library", "LiveTools", "Looks", "Shoots", "Shortcuts", "Wireless"}
# Files whose names are shown through loc(key:), too.
TABLES = [
    ("Shortcuts/KeyCommand.swift", r'\brow\(\.\w+, "([^"]+)"'),
    ("Shortcuts/KeyCommand.swift", r'FixedKeys\(title: "([^"]+)"'),
    ("Shortcuts/Shortcut.swift", r'\("([A-Z][^"]+)", "([^"]+)"\)'),
    ("Shortcuts/Shortcut.swift", r'", "([A-Z][^"]+)"\)'),
    ("CommandBox/CommandNames.swift", r': \.init\("([^"]+)"'),
    ("CommandBox/Wish.swift", r'\.\w+: \("([^"]+)", "'),
    ("CommandBox/BoxCatalog.swift", r'\.init\("[^"]*", "([^"\\]*(?:\\u\{\w+\}[^"\\]*)*)", "[^"]+", "([^"]+)"'),
    ("CommandBox/BoxCatalog.swift", r'\.init\("[^"]*", loc\(.*?\)\)?, "[^"]+", "([^"]+)"'),
    ("CommandBox/BoxCatalog.swift", r'\("([A-Z][^"]+)", \["'),
    ("CanonPTP/CanonValue.swift", r'\b\w+: "([^"]+)"'),
    ("SonyPTP/SonyValue.swift", r'\b\w+: "([A-Z][^"]+)"'),
    ("Shoots/Naming.swift", r'case \.\w+: "([A-Z][^"]+)"'),
    # The pages for phones and clients.
    *[(f"ClientPage/{each}HTML.swift", r'\\#\(word\("([^"]+)"\)\)') for each in ("ClientPage", "RemotePage", "PageLock")],
    ("Manual/MainUse.swift", r'case \.\w+: "([A-Z][^"]+)"'),
]
# Texts that are put together, one for each word that can come.
MORE = [
    "Or open %@ in its browser and enter this number:",
    "Red", "Yellow", "Green", "Blue", "Purple", "White", "Pick", "Reject", "On", "Off", "Never", "Hold",
    "small steps", "medium steps", "large steps", "by aperture", "by ISO", "by shutter speed", "exposure", "temperature", "tint", "crop",
    "1 photo copied", "%@ photos copied", "%@ could not be copied", "1 photo exported", "%@ photos exported", "%@ could not be exported",
    *[f"Photo {much}{way}" for much in ("", "a bit ", "much ") for way in ("warmer", "cooler")],
    *[f"{place}{side}" for place in ("second from the ", "third from the ", "fourth from the ", "fifth from the ", "%@th from the ") for side in ("left", "right")],
    *[f"at the {place}" for place in ("top", "bottom", "top left", "top right", "bottom left", "bottom right")], "on the left", "on the right", "in the middle",
    *[each for word in ("photo", "Photo", "movie", "Movie", "RAW file", "star", "file", "new photo", "more photo", "more folder", "more problem") for each in (f"1 {word}", f"%@ {word}s")],
    *[size + fine for size in ("Large", "Medium", "Small", "Medium 1", "Medium 2", "Small 1", "Small 2", "Small 3") for fine in ("", " Normal", " Fine")],
]
# The same in every language.
NAMES = {"HDR", "%@: %@", "%@: %@.", "%@", "%@ EV", "ISO %@", "ISO", "Av", "Tv", "Fv", "SCN", "CA", "A+", "RAW", "JPEG", "HSB", "Lab", "RGB", "sRGB", "Adobe RGB", "Display P3", "Clickstop", "AirDrop", "Lightroom",
         "Lightroom Classic", "PC 1", "PC 2", "PC 3", "PC 4", "PC 5", "AF-S", "AF-C", "DMF", "C1", "C2", "C3", " Normal", " Fine", "Tab", "Rec. 709", "DRO", "DRO+", "DRO Auto", "HDR Auto", "AF-A", "AF-D"}
NAMES |= {f"DRO {each}" for each in range(1, 6)} | {f"HDR {each} EV" for each in range(1, 7)}


def table(path):
    s = open(path, encoding="utf-8").read()
    found = {}
    for left, right in re.findall(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', s, re.M):
        unquote = lambda text: re.sub(r"\\(.)", lambda sign: ESCAPES.get(sign[1], sign[1]), text)
        if unquote(left) in found:
            sys.exit(f"{path}: twice: {left}")
        found[unquote(left)] = unquote(right)
    lines = [line for line in s.split("\n") if line.startswith('"')]
    if len(lines) != len(found):
        sys.exit(f"{path}: {len(lines) - len(found)} lines cannot be read")
    return found


def values(text):
    """How many values a text takes, and whether it names a place that is not there."""
    text = text.replace("%%", "")
    return len(re.findall(r"%@", text)), sorted(int(each) for each in re.findall(r"%(\d+)\$@", text))


def main():
    tables = {"Localizable": wanted(), "Help": wanted_help()}
    if len(sys.argv) > 1 and sys.argv[1] == "--missing":
        name = sys.argv[3] if len(sys.argv) > 3 else "Localizable"
        path, keys = f"{root}/Resources/{sys.argv[2]}.lproj/{name}.strings", tables[name]
        have = table(path) if os.path.exists(path) else {}
        return print(json.dumps({each: keys[each][0] for each in keys if each not in have}, ensure_ascii=False, indent=0))
    problems = []
    for language in LANGUAGES:
        for name, keys in tables.items():
            have = table(f"{root}/Resources/{language}.lproj/{name}.strings")
            problems += [f"{language}: no translation of “{each}” ({keys[each][0]})" for each in keys if each not in have]
            problems += [f"{language}: “{each}” is not in the app any more" for each in have if each not in keys]
            problems += [f"{language}: “{each}” is empty" for each, text in have.items() if not text.strip()]
            for each, text in have.items():
                if name == "Help":
                    # The keys and links have to be there, or people read of a key and do not see it.
                    if signs(each) != signs(text):
                        problems.append(f"{language}: “{each}” has other keys or links than its translation “{text}”")
                    continue
                (count, _), (free, placed) = values(each), values(text)
                if count and not (free == count and not placed or not free and placed == list(range(1, count + 1))):
                    problems.append(f"{language}: “{each}” has {count} values, and its translation “{text}” does not")
    print("\n".join(problems[:200]) or f"{len(tables['Localizable'])} texts and {len(tables['Help'])} of the help, each in {len(LANGUAGES) + 1} languages")
    sys.exit(bool(problems))


def signs(text):
    """The keys and the links of a text of the manual."""
    return set(re.findall(r"\{[^}]+\}|\]\([^)]+\)", text))


if __name__ == "__main__":
    main()
