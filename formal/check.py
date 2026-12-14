"""Prove the flattened Yosys miter by evaluating its Boolean network with CUDD."""
import json
from pathlib import Path
from dd.cudd import BDD

m = json.loads(Path('build/proof.json').read_text())['modules']['proof']
bdd = BDD()
bdd.configure(reordering=False)
values = {'0': bdd.false, '1': bdd.true}
# Branch on fault locations before the 32 symbolic payload bits.
for port in ('a', 'b', 'data'):
    for i, bit in enumerate(m['ports'][port]['bits']):
        name = f'{port}{i}'
        bdd.declare(name)
        values[bit] = bdd.var(name)
gates = {}
for cell in m['cells'].values():
    if cell['type'] != '$scopeinfo':
        gates[cell['connections']['Y'][0]] = cell

def evaluate(bit):
    if bit in values:
        return values[bit]
    cell = gates[bit]
    op = cell['type']
    def pin(k):
        return evaluate(cell['connections'][k][0])
    a = pin('A')
    if op == '$_NOT_':
        value = ~a
    elif op == '$_MUX_':
        value = bdd.ite(pin('S'), pin('B'), a)
    else:
        value = bdd.apply({'$_XOR_':'xor', '$_OR_':'or', '$_AND_':'and'}[op], a, pin('B'))
    values[bit] = value
    return value

ok = evaluate(m['ports']['ok']['bits'][0])
if ok != bdd.true:
    raise SystemExit(f'Counterexample: {bdd.pick(~ok)}')
print('PASS: combinational SECDED miter is true for every 32-bit payload and both 6-bit fault indices')
