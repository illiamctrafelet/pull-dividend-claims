#!/usr/bin/env python3
"""Compile the dividend contract and write .bin/.abi artifacts."""

import argparse
import json
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "DividendClaims.sol"


def find_solc(explicit):
    if explicit:
        return explicit
    found = shutil.which("solc")
    if found is None:
        raise SystemExit("solc not found on PATH, pass --solc /path/to/solc")
    return found


def compile_contract(solc, out_dir):
    result = subprocess.run(
        [solc, "--combined-json", "bin,abi", "--optimize", str(SOURCE)],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        return result.returncode
    payload = json.loads(result.stdout)
    out_dir.mkdir(parents=True, exist_ok=True)
    written = 0
    for key, entry in payload.get("contracts", {}).items():
        name = key.rsplit(":", 1)[-1]
        (out_dir / (name + ".bin")).write_text(entry["bin"] + "\n")
        abi = entry["abi"]
        if isinstance(abi, str):
            abi = json.loads(abi)
        (out_dir / (name + ".abi")).write_text(json.dumps(abi, indent=2) + "\n")
        written += 1
    print("wrote %d contract artifact(s) to %s" % (written, out_dir))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description="compile DividendClaims.sol")
    parser.add_argument("--solc", default=None, help="path to the solc binary")
    parser.add_argument("--out", default="build", help="artifact directory")
    args = parser.parse_args(argv)
    out_dir = (ROOT / args.out).resolve()
    return compile_contract(find_solc(args.solc), out_dir)


if __name__ == "__main__":
    raise SystemExit(main())
