"""Comparar un helper de filtrado efímero y el mismo proceso reutilizado.
Ejecutar con Python 3 en Linux, g++ y rustc disponibles. Datos sintéticos.
"""
import platform, shutil, random, statistics, subprocess, sys, tempfile, time
from pathlib import Path

CPP = r'''
#include <iostream>
#include <string>
#include <vector>
int main() {
    std::ios::sync_with_stdio(false);
    std::vector<std::string> rows;
    std::string s;
    while (std::getline(std::cin,s) && !s.empty()) rows.push_back(s);
    while (std::getline(std::cin,s)) {
        int n=0;
        for (auto &r:rows) n+=r.find(s)!=std::string::npos;
        std::cout << n << std::endl;
    }
}
'''
RUST = r'''
use std::io::{self,BufRead,Write};
fn main() {
    let mut lines=io::stdin().lock().lines().map(Result::unwrap);
    let rows: Vec<_>=lines.by_ref().take_while(|x| !x.is_empty()).collect();
    for s in lines {
        let n=rows.iter().filter(|r|r.contains(s.as_str())).count();
        println!("{}",n);
        io::stdout().flush().unwrap();
    }
}
'''
PYTHON = '''
import sys
rows=[]
for row in sys.stdin:
    if row=="\\n": break
    rows.append(row.rstrip("\\n"))
for s in sys.stdin:
    q=s.rstrip("\\n")
    print(sum(q in row for row in rows), flush=True)
'''
TYPESCRIPT = '''
import {createInterface} from 'node:readline'
const rows: string[] = []
let ready = false
for await (const line of createInterface({input:process.stdin})) {
    if (!ready) {
        if (!line) ready = true
        else rows.push(line)
        continue
    }
    let n = 0
    for (const r of rows) if (r.includes(line)) n++
    console.log(n)
}
'''
rows=[f'{i:05d} '+('audio','libro','audio mono','editor','libreta')[i%5] for i in range(5000)]
payload=('\n'.join(rows)+'\n\n').encode()
queries=['audio','mono','123','libr','sin resultados']*8
expected={q:sum(q in row for row in rows) for q in set(queries)}
def run(argv):
    start=time.perf_counter_ns()
    with subprocess.Popen(argv,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as p:
        p.stdin.write(payload)
        def ask(q):
            p.stdin.write(q.encode()+b'\n')
            p.stdin.flush()
            if int(p.stdout.readline())!=expected[q]:
                raise RuntimeError('Resultado incorrecto')
        ask('audio')
        first=(time.perf_counter_ns()-start)/1e6
        samples=[]
        for q in queries:
            t=time.perf_counter_ns()
            ask(q)
            samples.append((time.perf_counter_ns()-t)/1e6)
        mem=Path(f'/proc/{p.pid}/smaps_rollup').read_text()
        pss=int(next(l for l in mem.splitlines() if l.startswith('Pss:')).split()[1])
        p.stdin.close()
        if p.wait(timeout=3): raise RuntimeError('Error del proceso')
    return first, samples, pss

def main():
    print(platform.release(),platform.python_version())
    with tempfile.TemporaryDirectory() as temp:
        d=Path(temp)
        commands={'Python':[sys.executable,str(d/'helper.py')]}
        (d/'helper.py').write_text(PYTHON)
        for name,compiler,ext,src in [('C++','g++','cpp',CPP),('Rust','rustc','rs',RUST)]:
            print(subprocess.check_output([compiler,'--version'],text=True).splitlines()[0])
            path=d/('helper.'+ext)
            path.write_text(src)
            program=d/('helper-'+ext)
            subprocess.run([compiler,'-O2' if ext=='cpp' else '-O',path,'-o',program],check=True)
            commands[name]=[program]
        if shutil.which('node') and subprocess.run(['node','--input-type=module','-e',
              'process.exit(process.features.typescript ? 0 : 1)']).returncode==0:
            print('Node',subprocess.check_output(['node','-v'],text=True).strip())
            (d/'helper.mts').write_text(TYPESCRIPT)
            commands['TS/Node']=['node',str(d/'helper.mts')]
        rng=random.Random(43)
        data={name:[] for name in commands}
        for i in range(13):
            order=list(commands)
            rng.shuffle(order)
            for name in order:
                result=run(commands[name])
                if i: data[name].append(result)
        print('Lenguaje | Primera respuesta ms | Mediana ms | p95 ms | PSS KiB')
        for name,values in data.items():
            first,samples,mem=zip(*values)
            flat=sorted(v for batch in samples for v in batch)
            print(name,round(statistics.median(first),3),round(statistics.median(flat),3),
                  round(flat[len(flat)*95//100-1],3),statistics.median(mem),sep=' | ')
if __name__=='__main__': main()
