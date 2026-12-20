#!/usr/bin/env python3
"""Refuse any file under a secrets/ directory that is not SOPS-encrypted (pre-commit hook).

Replaces yuvipanda/pre-commit-hook-ensure-sops, which demands that EVERY value is encrypted and so rejects
files encrypted with .sops.yaml's encrypted_regex (where apiVersion, kind and metadata stay readable on purpose).

A file passes only if:
  - it parses as YAML/JSON and has sops metadata with a MAC;
  - a creation rule in .sops.yaml matches its path;
  - every key that rule's encrypted_regex matches (at any depth) holds only ENC[...] strings beneath it,
    or, if the rule has no encrypted_regex, every value in the file is ENC[...];
  - at least one value is encrypted.
"""
import re
import sys

import yaml


def is_enc(node):
    if isinstance(node, str):
        return node.startswith("ENC[")
    if isinstance(node, list):
        return all(is_enc(i) for i in node)
    if isinstance(node, dict):
        return all(is_enc(v) for v in node.values())
    return False  # numbers, bools, null: sops would have encrypted them to strings


def count_enc(node):
    if isinstance(node, str):
        return int(node.startswith("ENC["))
    if isinstance(node, list):
        return sum(count_enc(i) for i in node)
    if isinstance(node, dict):
        return sum(count_enc(v) for v in node.values())
    return 0


def plaintext_paths(node, regex, path=""):
    """Paths of keys matched by regex whose subtree is not fully encrypted."""
    bad = []
    if isinstance(node, dict):
        for k, v in node.items():
            p = f"{path}.{k}" if path else str(k)
            if regex.search(str(k)):
                if not is_enc(v):
                    bad.append(p)
            else:
                bad += plaintext_paths(v, regex, p)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            bad += plaintext_paths(v, regex, f"{path}[{i}]")
    return bad


def rule_for(filename, rules):
    for rule in rules:
        if re.search(rule.get("path_regex", ""), filename):
            return rule
    return None


def check(filename, rules):
    rule = rule_for(filename, rules)
    if rule is None:
        return "no creation rule in .sops.yaml matches this path"
    try:
        with open(filename) as f:
            docs = [d for d in yaml.safe_load_all(f) if d is not None]
    except yaml.YAMLError:
        return "not valid YAML/JSON, so not SOPS-encrypted"
    if len(docs) != 1 or not isinstance(docs[0], dict):
        return "expected one YAML/JSON mapping (SOPS writes one document)"
    doc = docs[0]
    meta = doc.get("sops")
    if not isinstance(meta, dict) or not meta.get("mac"):
        return "no sops metadata/MAC: not encrypted (run: sops --encrypt --in-place <file>)"
    body = {k: v for k, v in doc.items() if k != "sops"}
    if count_enc(body) == 0:
        return "no encrypted values at all"
    regex = rule.get("encrypted_regex")
    if regex:
        bad = plaintext_paths(body, re.compile(regex))
    else:
        bad = [k for k, v in body.items() if not is_enc(v)]
    if bad:
        return "plaintext values under: " + ", ".join(bad)
    return None


def main(files):
    try:
        with open(".sops.yaml") as f:
            rules = (yaml.safe_load(f) or {}).get("creation_rules") or []
    except FileNotFoundError:
        rules = []
    failed = False
    for filename in files:
        problem = check(filename, rules)
        if problem:
            print(f"{filename}: {problem}")
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
