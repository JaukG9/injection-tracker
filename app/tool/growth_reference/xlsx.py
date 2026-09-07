import zipfile, re, sys
from xml.etree import ElementTree as ET
NS='{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'

def col_idx(ref):
    m=re.match(r'([A-Z]+)',ref); n=0
    for ch in m.group(1): n=n*26+(ord(ch)-64)
    return n-1

def read(path, sheet=0):
    z=zipfile.ZipFile(path)
    shared=[]
    if 'xl/sharedStrings.xml' in z.namelist():
        r=ET.fromstring(z.read('xl/sharedStrings.xml'))
        for si in r.findall(NS+'si'):
            shared.append(''.join(t.text or '' for t in si.iter(NS+'t')))
    names=[n for n in z.namelist() if re.match(r'xl/worksheets/sheet\d+\.xml$',n)]
    names.sort(key=lambda n:int(re.search(r'(\d+)',n.split('/')[-1]).group(1)))
    root=ET.fromstring(z.read(names[sheet]))
    rows=[]
    for row in root.iter(NS+'row'):
        cells={}
        for c in row.findall(NS+'c'):
            ref=c.get('r'); t=c.get('t'); v=c.find(NS+'v')
            if t=='inlineStr':
                is_=c.find(NS+'is'); val=''.join(x.text or '' for x in is_.iter(NS+'t')) if is_ is not None else ''
            elif v is None: continue
            elif t=='s': val=shared[int(v.text)]
            else: val=v.text
            cells[col_idx(ref)]=val
        if cells:
            w=max(cells)+1
            rows.append([cells.get(i,'') for i in range(w)])
    return rows

if __name__=='__main__':
    rows=read(sys.argv[1])
    print('rows:',len(rows))
    for r in rows[:4]: print(r[:10])
    print('...')
    for r in rows[-2:]: print(r[:10])
