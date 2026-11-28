"""Validated distribution settings shared by the catalog CLI and PowerShell."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import re
import yaml

# Treat ISO language code "no" as a string, following YAML 1.2 boolean rules.
class ConfigLoader(yaml.SafeLoader):
    pass


ConfigLoader.yaml_implicit_resolvers = {
    key: [(tag, pattern) for tag, pattern in values if tag != "tag:yaml.org,2002:bool"]
    for key, values in yaml.SafeLoader.yaml_implicit_resolvers.items()
}
ConfigLoader.add_implicit_resolver("tag:yaml.org,2002:bool", re.compile(r"^(?:true|false)$", re.I), list("tTfF"))


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CONFIG = ROOT / "build.yaml"


def _string(value, field, *, empty=False):
    if not isinstance(value, str) or (not empty and not value.strip()) or any(c in value for c in "\r\n\0"):
        raise ValueError(f"{field} must be a single-line string")
    return value.strip()


def load_config(path: Path = DEFAULT_CONFIG, version: str | None = None) -> dict:
    data = yaml.load(Path(path).read_text(encoding="utf-8-sig"), Loader=ConfigLoader)
    if not isinstance(data, dict) or set(data) != {"version", "language"}:
        raise ValueError("YAML must contain version and language")
    configured_version = _string(data["version"], "version")
    version = _string(version, "version") if version is not None else configured_version
    if not re.fullmatch(r"[0-9A-Za-z._-]+", version):
        raise ValueError("Invalid distribution version")
    language = data["language"]
    if not isinstance(language, dict) or not {"code", "name"} <= set(language) or set(language) - {"code", "name", "aliases", "font"}:
        raise ValueError("language requires code/name; optional fields are aliases/font")
    code = _string(language["code"], "language.code").replace("_", "-")
    if not re.fullmatch(r"[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", code):
        raise ValueError("Invalid language code")
    name = _string(language["name"], "language.name")
    aliases = language.get("aliases", [])
    if not isinstance(aliases, list):
        raise ValueError("language.aliases must be a list")
    aliases = [_string(value, "language.aliases") for value in aliases]
    if any("|" in value for value in [name, *aliases]):
        raise ValueError("Language names/aliases cannot contain |")
    font = _string(language.get("font", ""), "language.font", empty=True)
    package_name = "HellishQuartJP-" + code
    return {"version": version, "language": {"code": code, "name": name, "aliases": aliases, "font": font},
            "po_file": str((ROOT / "../po" / code / (code + ".po")).resolve()),
            "mo_file": str(ROOT / "build" / (code + ".mo")),
            "package_name": package_name,
            "zip_name": f"HellishQuartJP-{version}-{code}-Unity2023.2.22-win-x64.zip"}


def main():
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--version")
    args = parser.parse_args()
    try:
        config = load_config(args.config, args.version)
    except (OSError, ValueError, yaml.YAMLError) as error:
        parser.error(str(error))
    print(json.dumps(config, ensure_ascii=True))


if __name__ == "__main__":
    main()
