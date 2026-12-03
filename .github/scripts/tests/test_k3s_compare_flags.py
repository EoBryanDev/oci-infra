"""Testes do k3s-compare-flags.py (stdlib, sem dependencias).

Rodar: python3 -m unittest discover -s .github/scripts/tests -v
"""
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

SCRIPT = os.path.join(os.path.dirname(__file__), "..", "k3s-compare-flags.py")
_spec = importlib.util.spec_from_file_location("k3s_compare_flags", SCRIPT)
cf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cf)

BASE = [
    "--node-ip 10.0.0.10",
    "--advertise-address 10.0.0.10",
    "--node-external-ip 203.0.113.5",
    "--tls-san 203.0.113.5",
    "--tls-san 10.0.0.10",
    "--flannel-iface enp0s6",
]


def ansible_log(mode):
    flags = f"--write-kubeconfig-mode {mode} " + " ".join(BASE)
    return (
        "TASK [k3s_master : Mostrar flags calculadas] ***\n"
        "ok: [master-node] => {\n"
        f"    \"msg\": {json.dumps(flags)}\n"
        "}\n"
    )


def unit_text(mode, extra=()):
    # Formato gerado pelo install.sh do k3s: cada argumento entre aspas simples, com continuacao.
    args = ["--write-kubeconfig-mode", mode]
    for pair in list(BASE) + list(extra):
        args += pair.split(" ", 1)
    lines = ["# /etc/systemd/system/k3s.service", "[Service]", "ExecStart=/usr/local/bin/k3s \\", "    server \\"]
    lines += [f"\t'{a}' \\" for a in args[:-1]] + [f"\t'{args[-1]}' \\", ""]
    return "\n".join(lines) + "\n"


class CompareTest(unittest.TestCase):
    def test_identical_flags_pass(self):
        exp = ["--write-kubeconfig-mode 0600"] + BASE
        self.assertEqual(cf.compare(exp, list(reversed(exp))), ([], [], []))

    def test_allowed_pair_passes(self):
        exp = ["--write-kubeconfig-mode 0600"] + BASE
        live = ["--write-kubeconfig-mode 644"] + BASE
        missing, extra, allowed = cf.compare(exp, live)
        self.assertEqual((missing, extra), ([], []))
        self.assertEqual(allowed, [("--write-kubeconfig-mode 0600", "--write-kubeconfig-mode 644")])

    def test_other_differences_fail(self):
        cases = [
            # mesmo flag, valores fora do par exato
            (["--write-kubeconfig-mode 0600"] + BASE, ["--write-kubeconfig-mode 0644"] + BASE),
            (["--write-kubeconfig-mode 600"] + BASE, ["--write-kubeconfig-mode 644"] + BASE),
            (["--write-kubeconfig-mode 644"] + BASE, ["--write-kubeconfig-mode 0600"] + BASE),
            # flag faltando ou sobrando
            (["--write-kubeconfig-mode 0600"] + BASE, BASE),
            (["--write-kubeconfig-mode 0600"] + BASE, ["--write-kubeconfig-mode 0600"] + BASE + ["--disable traefik"]),
            # par permitido + outra diferenca: a outra ainda falha
            (["--write-kubeconfig-mode 0600"] + BASE, ["--write-kubeconfig-mode 644"] + BASE[:-1] + ["--flannel-iface eth0"]),
        ]
        for exp, live in cases:
            with self.subTest(exp=exp, live=live):
                missing, extra, _ = cf.compare(exp, live)
                self.assertTrue(missing or extra)


class MainTest(unittest.TestCase):
    def run_main(self, log, unit):
        with tempfile.TemporaryDirectory() as d:
            paths = []
            for name, text in (("log", log), ("unit", unit)):
                p = os.path.join(d, name)
                with open(p, "w", encoding="utf-8") as fh:
                    fh.write(text)
                paths.append(p)
            summary = os.path.join(d, "summary.md")
            argv, sys.argv = sys.argv, ["k3s-compare-flags.py", paths[0], paths[1], summary]
            out = io.StringIO()
            try:
                with redirect_stdout(out):
                    rc = cf.main()
            finally:
                sys.argv = argv
            if not os.path.exists(summary):
                return rc, out.getvalue()
            with open(summary, encoding="utf-8") as fh:
                return rc, fh.read()

    def test_identical_exit_0(self):
        rc, text = self.run_main(ansible_log("0600"), unit_text("0600"))
        self.assertEqual(rc, 0)
        self.assertIn("**Sem diferencas.**", text)

    def test_allowed_pair_exit_0_and_reported(self):
        rc, text = self.run_main(ansible_log("0600"), unit_text("644"))
        self.assertEqual(rc, 0)
        self.assertIn("diferenca PERMITIDA", text)
        self.assertIn("`--write-kubeconfig-mode 644` (diferenca permitida)", text)
        self.assertIn("**Sem diferencas alem das permitidas.**", text)

    def test_other_difference_exit_1(self):
        rc, text = self.run_main(ansible_log("0600"), unit_text("644", extra=["--disable traefik"]))
        self.assertEqual(rc, 1)
        self.assertIn("**DIFERENCA**", text)
        self.assertIn("so no unit vivo: `--disable traefik`", text)

    def test_unparseable_exit_2(self):
        rc, _ = self.run_main("nada aqui\n", unit_text("644"))
        self.assertEqual(rc, 2)


if __name__ == "__main__":
    unittest.main()
