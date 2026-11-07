"""Exercise generated DPI hooks using fake iptables only, never the host firewall."""

import json
import os
import shlex
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class DpiTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.state = self.root / "rules.json"
        self.rules = {
            tool: {"OUTPUT": [], "POSTROUTING": [["-j", "unrelated-chain"]], "unrelated-chain": []}
            for tool in ("iptables", "ip6tables")
        }
        self.save()
        mock = self.root / "iptables"
        mock.write_text(f"#!{sys.executable} -S\n" + '''import json
import os
import sys

tool = os.path.basename(sys.argv[0])
path = os.environ["DPI_STATE"]
with open(path) as source:
    state = json.load(source)
args = sys.argv[1:]
assert args[:3] == ["-w", "-t", "mangle"], args
operation, chain, *rule = args[3:]
chains = state[tool]
if operation == "-N":
    if chain in chains:
        sys.exit(1)
    chains[chain] = []
elif operation == "-X":
    if chain not in chains or chains[chain] or any(["-j", chain] == entry[-2:] for entries in chains.values() for entry in entries):
        sys.exit(1)
    del chains[chain]
elif operation == "-F":
    if chain not in chains:
        sys.exit(1)
    chains[chain] = []
elif operation == "-D":
    if chain not in chains or rule not in chains[chain]:
        sys.exit(1)
    chains[chain].remove(rule)
elif operation == "-A":
    assert chain in chains, chain
    chains[chain].append(rule)
else:
    raise AssertionError(args)
with open(path, "w") as destination:
    json.dump(state, destination)
''')
        mock.chmod(0o755)
        (self.root / "ip6tables").symlink_to(mock)

    def save(self):
        self.state.write_text(json.dumps(self.rules))

    def run_hook(self, name):
        result = subprocess.run(
            [os.environ["DPI_BASH"], "-e", os.environ[f"DPI_{name}"]],
            env={"PATH": str(self.root), "DPI_STATE": str(self.state)},
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.rules = json.loads(self.state.read_text())

    def assert_clean(self):
        for chains in self.rules.values():
            self.assertNotIn("clara-dpi", chains)
            self.assertEqual(chains["OUTPUT"], [])
            self.assertEqual(chains["POSTROUTING"], [["-j", "unrelated-chain"]])

    def assert_installed(self):
        for chains in self.rules.values():
            self.assertEqual(chains["POSTROUTING"], [["-j", "unrelated-chain"]])
            self.assertEqual(chains["OUTPUT"], [
                shlex.split("-p tcp -m multiport --dports 80,443 -j clara-dpi"),
                shlex.split("-p udp --dport 443 -j clara-dpi"),
            ])
            rules = chains["clara-dpi"]
            self.assertEqual(rules[0], shlex.split("-m mark --mark 0x40000000/0x40000000 -j RETURN"))
            self.assertIn(shlex.split("-o tailscale0 -j RETURN"), rules)
            self.assertEqual(rules[-1], shlex.split(
                "-m conntrack --ctdir ORIGINAL -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:12 "
                "-j NFQUEUE --queue-num 200 --queue-bypass"
            ))
        self.assertIn(shlex.split("-d 192.168.0.0/16 -j RETURN"), self.rules["iptables"]["clara-dpi"])
        self.assertIn(shlex.split("-d fc00::/7 -j RETURN"), self.rules["ip6tables"]["clara-dpi"])

    def seed_legacy(self):
        for tool, count in (("iptables", 3), ("ip6tables", 1)):
            for port in (80, 443):
                rule = shlex.split(
                    f"-p tcp --dport {port} -m connbytes --connbytes-dir=original "
                    "--connbytes-mode=packets --connbytes 1:6 -m mark ! --mark 0x40000000/0x40000000 "
                    "-j NFQUEUE --queue-num 200 --queue-bypass"
                )
                self.rules[tool]["POSTROUTING"].extend([rule] * count)
        self.save()

    def test_repeated_start_is_idempotent(self):
        self.run_hook("START")
        self.assert_installed()
        first = self.rules
        self.run_hook("START")
        self.assert_installed()
        self.assertEqual(self.rules, first)

    def test_asymmetric_legacy_duplicates_are_removed(self):
        self.seed_legacy()
        self.run_hook("START")
        self.assert_installed()

    def test_reload_and_repeated_stop(self):
        for _ in range(3):
            self.run_hook("START")
            self.assert_installed()
            self.run_hook("STOP")
            self.assert_clean()
        self.run_hook("STOP")
        self.assert_clean()

    def test_disable_removes_owned_and_legacy_rules(self):
        self.run_hook("START")
        self.seed_legacy()
        self.run_hook("DISABLED")
        self.assert_clean()
        self.run_hook("DISABLED")
        self.assert_clean()

    def test_other_nfqueue_rules_are_preserved(self):
        sentinel = shlex.split("-p tcp --dport 443 -j NFQUEUE --queue-num 201 --queue-bypass")
        for chains in self.rules.values():
            chains["POSTROUTING"].append(sentinel)
        self.save()
        self.run_hook("START")
        self.run_hook("STOP")
        for chains in self.rules.values():
            self.assertIn(sentinel, chains["POSTROUTING"])

    def test_ipv4_only_configuration_does_not_touch_ipv6(self):
        original = self.rules["ip6tables"]
        self.run_hook("IPV4")
        self.assertEqual(self.rules["ip6tables"], original)
        self.assertIn("clara-dpi", self.rules["iptables"])


if __name__ == "__main__":
    unittest.main()
