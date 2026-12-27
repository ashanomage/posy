# Writes test/Types.sol: the contracts as plain interfaces, read from the real build in out/. The tests use these and deploy
# the built files, so what is tested is byte for byte what gets deployed. Run after `forge build src`: python test/make_types.py
import os, re, shutil, subprocess
C = os.environ.get("CAST") or shutil.which("cast") or os.path.expanduser("~/tools/foundry/cast.exe")
o = '// SPDX-License-Identifier: MIT\npragma solidity ^0.8.28;\n// Made by test/make_types.py from the build. Do not edit.\nimport "../src/Base.sol";\n'
for n, f in [("PosyLauncher", "PosyLauncher"), ("BasketLocker", "BasketLocker"), ("Works", "Works"), ("Rules", "Rules"), ("Rulebook", "Rules"), ("Feeder", "Feeder"), ("One", "One"), ("Coin", "Coin"), ("Door", "Door"), ("Purse", "Steward"), ("Steward", "Steward"), ("Start", "Start")]:
    s = subprocess.run([C, "interface", "-n", n, f"out/{f}.sol/{n}.json"], capture_output=True, text=True, check=True).stdout
    s = s[s.index("interface " + n):]; s = re.sub(r"    struct PoolKey \{.*?\n    \}\n\n?", "", s, flags=re.S)
    for a, t in [("locker", "BasketLocker"), ("works", "Works"), ("book", "Rulebook"), ("master", "Rules"), ("door", "Door"), ("steward", "Steward")]: s = s.replace(f"function {a}() external view returns (address)", f"function {a}() external view returns ({t})")
    o += s + "\n"
open("test/Types.sol", "w", newline="\n").write(o)
