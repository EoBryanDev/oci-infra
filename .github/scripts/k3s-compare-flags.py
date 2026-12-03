#!/usr/bin/env python3
"""Compare as flags calculadas pelo Ansible (k3s_server_flags) com o ExecStart do unit vivo.

Uso: k3s-compare-flags.py <log-do-playbook> <saida-do-systemctl-cat> [<resumo.md>]

- Do log do playbook: pega o `msg` da task de debug que contem `--write-kubeconfig-mode`.
- Do unit: pega SOMENTE a linha `ExecStart=` (com continuacoes `\\`), remove aspas e
  o binario/subcomando (`k3s server`).
- Normaliza: cada flag vira um par "--flag valor"; a comparacao ignora ordem e espaco.
- Sai com 1 em QUALQUER diferenca (faltando ou sobrando), 2 se nao conseguir parsear.
- Unica excecao (EOB-369): o par ALLOWED_DIFFS (Ansible `--write-kubeconfig-mode 0600`
  x unit vivo `--write-kubeconfig-mode 644`) e reportado como diferenca esperada e nao falha.
  O proximo upgrade regrava o unit com 0600 e o par deixa de aparecer.
"""
import json
import re
import shlex
import sys
from collections import Counter


def pairs(tokens):
    out, i = [], 0
    while i < len(tokens):
        tok = tokens[i]
        if tok.startswith("--"):
            if "=" in tok:
                flag, val = tok.split("=", 1)
                out.append(f"{flag} {val}")
                i += 1
            elif i + 1 < len(tokens) and not tokens[i + 1].startswith("--"):
                out.append(f"{tok} {tokens[i + 1]}")
                i += 2
            else:
                out.append(tok)
                i += 1
        else:
            out.append(tok)
            i += 1
    return out


# (esperado no Ansible, presente no unit vivo): diferencas conhecidas e aceitas.
# Somente pares EXATOS; qualquer outra diferenca continua falhando.
ALLOWED_DIFFS = (
    ("--write-kubeconfig-mode 0600", "--write-kubeconfig-mode 644"),
)


def compare(exp, live):
    """Retorna (missing, extra, allowed): missing = so no Ansible, extra = so no unit vivo,
    allowed = pares de ALLOWED_DIFFS encontrados (removidos de missing/extra)."""
    missing = Counter(exp) - Counter(live)
    extra = Counter(live) - Counter(exp)
    allowed = []
    for want, have in ALLOWED_DIFFS:
        if missing[want] > 0 and extra[have] > 0:
            missing[want] -= 1
            extra[have] -= 1
            allowed.append((want, have))
    return sorted(missing.elements()), sorted(extra.elements()), allowed


def expected_flags(log_text):
    for line in log_text.splitlines():
        m = re.match(r'\s*"msg":\s*(".*")\s*,?\s*$', line)
        if m and "--write-kubeconfig-mode" in m.group(1):
            return pairs(shlex.split(json.loads(m.group(1))))
    raise ValueError("msg com k3s_server_flags nao encontrado no log do playbook")


def live_flags(unit_text):
    lines = unit_text.splitlines()
    for idx, line in enumerate(lines):
        if line.startswith("ExecStart="):
            block = line[len("ExecStart="):]
            while block.rstrip().endswith("\\") and idx + 1 < len(lines):
                block = block.rstrip()[:-1] + " " + lines[idx + 1]
                idx += 1
            toks = shlex.split(block)
            # toks[0] = binario (/usr/local/bin/k3s); depois o subcomando "server"
            if len(toks) < 2 or toks[1] != "server":
                raise ValueError(f"ExecStart inesperado: {block.strip()}")
            return pairs(toks[2:])
    raise ValueError("linha ExecStart= nao encontrada na saida de 'systemctl cat k3s'")


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    try:
        exp = expected_flags(open(sys.argv[1], encoding="utf-8").read())
        live = live_flags(open(sys.argv[2], encoding="utf-8").read())
    except (ValueError, OSError) as err:
        print(f"ERRO ao ler flags: {err}")
        return 2

    # missing: esperadas pelo Ansible, ausentes no unit vivo; extra: no unit vivo, que o Ansible removeria
    missing, extra, allowed = compare(exp, live)

    report = [
        "### Flags do k3s: Ansible (k3s_server_flags) x unit vivo (ExecStart)",
        "",
        "| Ansible (calculado) | Unit vivo |",
        "|---|---|",
    ]
    allowed_exp = {w for w, _ in allowed}
    allowed_live = {h for _, h in allowed}

    def cell(value, allowed_values):
        if not value:
            return ""
        mark = " (diferenca permitida)" if value in allowed_values else ""
        return f"`{value}`{mark}"

    se, sl = sorted(exp), sorted(live)
    for i in range(max(len(se), len(sl))):
        a = se[i] if i < len(se) else ""
        b = sl[i] if i < len(sl) else ""
        report.append(f"| {cell(a, allowed_exp)} | {cell(b, allowed_live)} |")
    report.append("")
    for want, have in allowed:
        report.append(
            f"- diferenca PERMITIDA (esperada, EOB-369): Ansible `{want}` x unit vivo `{have}`"
            " (o upgrade regrava o unit com o valor do Ansible)"
        )
    if missing or extra:
        report.append("**DIFERENCA** (o upgrade reescreveria o unit): abortar.")
        report += [f"- so no Ansible: `{x}`" for x in missing]
        report += [f"- so no unit vivo: `{x}`" for x in extra]
    elif allowed:
        report.append("**Sem diferencas alem das permitidas.**")
    else:
        report.append("**Sem diferencas.**")
    text = "\n".join(report)
    print(text)
    if len(sys.argv) > 3:
        with open(sys.argv[3], "a", encoding="utf-8") as fh:
            fh.write(text + "\n")
    return 1 if (missing or extra) else 0


if __name__ == "__main__":
    sys.exit(main())
