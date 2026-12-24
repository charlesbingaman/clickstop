"""Compares two files about the actions for Apple's Shortcuts by what matters to people: names, titles, parameters and choices."""
import json
import sys


def reduced(value):
    """Everything but what depends on the version of Xcode."""
    if isinstance(value, dict):
        return {key: reduced(item) for key, item in value.items() if key in KEPT or key[:1].isupper()}
    if isinstance(value, list):
        return [reduced(item) for item in value]
    return value


KEPT = {
    "actions", "entities", "enums", "queries", "autoShortcuts", "identifier", "title", "key", "parameters", "name", "isOptional",
    "cases", "displayRepresentation", "properties", "descriptionMetadata", "descriptionText", "openAppWhenRun", "actionIdentifier",
    "phraseTemplates", "shortTitle", "systemImageName", "defaultQueryIdentifier", "entityType",
    # How macOS finds the code of an action in the app.
    "mangledTypeName", "fullyQualifiedTypeName",
}


def read(path):
    try:
        with open(path, encoding="utf-8") as file:
            actions = reduced(json.load(file))
            # The tool writes these in another order each time.
            actions["enums"].sort(key=lambda item: item["identifier"])
            return json.dumps(actions, indent=1, sort_keys=True, ensure_ascii=False).splitlines()
    except FileNotFoundError:
        return []


new, kept = read(sys.argv[1]), read(sys.argv[2])
if new != kept:
    import difflib

    print("\n".join(list(difflib.unified_diff(kept, new, "kept", "code", lineterm="", n=2))[:80]))
    sys.exit(1)
