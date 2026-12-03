
from hashlib import sha256
import json
import os
import time


def _files(workspace):
    files = [workspace/name for name in (
        'Cargo.toml', 'src/lib.rs', 'src/left/other.rs', 'src/right/other.rs',
    )]
    hashes = {p.relative_to(workspace).as_posix(): sha256(p.read_bytes()).hexdigest()
              for p in files}
    texts = {i: p.read_bytes().decode('utf-8-sig').replace('\r\n','\n')
             for i, p in ((3,files[2]),(4,files[3]))}
    return hashes,texts


def _document(d,doc_id,texts,selection=None):
    return (d['windowCount']==1 and d['nativeWindowFocused'] and d['abi']==53
            and d['version']==1 and d['documentId']==doc_id
            and d['editor']=='other.rs 主编辑器' and d['text']==d['mirror']==texts[doc_id]
            and (selection is None or d['selection']==selection))


def accept(observe,key,click,clipboard,type_text,workspace,report):
    original,texts=_files(workspace)
    assert texts[3].count('\n')>80
    paths=['src/left/other.rs [Ln 1, Col 33]',
           'src/left/other.rs [Ln 82, Col 27]',
           'src/right/other.rs [Ln 1, Col 36]']
    menu_keys={'problems-table-copy','problems-table-copy-message'}

    def wait(name,predicate):
        d=observe(name,until=predicate)
        assert predicate(d),(name,d)
        return d

    def editor(d,selection=[7,7],doc=3):
        return _document(d,doc,texts,selection)

    def provider_ready(d):
        counts=[]
        for name in ('diagnostics','otherDiagnostics'):
            markers=[m for m in d[name] or [] if m['severity']==1 and m['documentVersion']==1]
            assert all(m['code']=='E0308' and m['source']=='rustc' for m in markers)
            counts.append(len(markers))
        return counts==[2,1] and not d['cleanDiagnostics']

    def view(d,items,focused=None,*,menu=False):
        rows=d['tableRows']
        return (editor(d) and not d['editorFocused'] and d['modeTooltip']=='显示为树'
                and [row['file'] for row in rows]==paths
                and [row['file'] for row in rows if row['selected']]==items
                and (focused is None or [row['file'] for row in rows if row['focused']]==[focused])
                and set(d['copyMenu'])==(menu_keys if menu else set()))

    def click_row(d,index,**options):
        row=d['tableRows'][index]
        assert row['file']==paths[index]
        cell=row['cells'][2]
        assert cell[2]-cell[0]>50
        click(cell,**options)

    readback={}
    def plain(name,expected):
        text=clipboard()
        assert text==expected,f'Unexpected plain clipboard content in {name}'
        readback[name]={'content':text,'kind':'plain'}

    def structured(name,indices):
        text=clipboard()
        assert isinstance(text,str),f'Missing clipboard text in {name}'
        try:
            copied=json.loads(text)
        except (ValueError,TypeError):
            raise AssertionError(f'Invalid diagnostic JSON in {name}') from None
        assert isinstance(copied,list) and len(copied)==len(indices),name
        for i,row in zip(indices,copied):
            raw=markers[i]
            resource=row.get('resource','').replace('\\','/')
            assert resource.endswith('/'+paths[i].split(' [')[0]),name
            assert row['severity']==8 and row['message']==raw['message'],name
            assert row['source']=='rustc' and row['code']=='E0308',name
            assert [row[k] for k in ('startLineNumber','startColumn','endLineNumber','endColumn')]==[
                raw[k]+1 for k in ('line','character','endLine','endCharacter')
            ],name
        readback[name]={'content':copied,'kind':'json'}

    initial=wait('ready',lambda d:_document(d,3,texts) and d['panelCollapsed'])
    if os.name!='nt' and initial['editorBounds']: click(initial['editorBounds'])
    key('ctrl+g')
    type_text('1:8')
    key('Return')
    wait('editor-caret-established',lambda d:editor(d) and d['editorFocused'])
    key('F1')
    type_text('rust-analyzer')
    key('Return')
    published=wait('provider-published-three-markers',lambda d:editor(d) and provider_ready(d))
    left=sorted((m for m in published['diagnostics'] if m['severity']==1),key=lambda m:m['line'])
    right=[m for m in published['otherDiagnostics'] if m['severity']==1]
    markers=left+right
    key('ctrl+shift+m')
    tree=wait('default-tree-with-three-diagnostics',
              lambda d:editor(d) and d['modeTooltip']=='显示为表格' and len(d['problemRows'])==3)
    click(tree['modeBounds'])
    selected=wait('table-default-has-no-selected-rows',lambda d:view(d,[]))
    click_row(selected,0,ctrl=True)
    first=wait('control-click-selects-first-row', lambda d:view(d,paths[:1],paths[0]))
    click_row(first,2,ctrl=True)
    two=[paths[0],paths[2]]
    multi=wait('control-click-selects-two-rows',lambda d:view(d,two,paths[2]))

    click_row(multi,0,secondary=True)
    selected_menu=wait('right-click-selected-row-keeps-multi-selection',
                       lambda d:view(d,two,menu=True))
    click(selected_menu['copyMenu']['problems-table-copy-message'])
    selected_message=wait('copy-message-restores-clicked-row-focus',lambda d:view(d,two,paths[0]))
    plain('selected-message','\n'.join(markers[i]['message'] for i in [0,2]))

    key('shift+F10')
    wait('shift-f10-opens-context-menu-for-focused-row',lambda d:view(d,two,menu=True))
    key('Escape')
    after_cancel=wait('escape-restores-focus-and-keeps-selection',lambda d:view(d,two,paths[0]))
    plain('cancel-preserves-clipboard','\n'.join(markers[i]['message'] for i in [0,2]))

    click_row(after_cancel,1,secondary=True)
    one_menu=wait('right-click-unselected-row-keeps-selection',lambda d:view(d,two,menu=True))
    click(one_menu['copyMenu']['problems-table-copy-message'])
    one=wait('copy-message-uses-only-unselected-focused-row',lambda d:view(d,two,paths[1]))
    plain('focused-only-message',markers[1]['message'])

    click_row(one,1,secondary=True)
    json_menu=wait('right-click-opens-structured-copy-option',lambda d:view(d,two,menu=True))
    click(json_menu['copyMenu']['problems-table-copy'])
    wait('structured-copy-restores-focus-without-preview',lambda d:view(d,two,paths[1]))
    structured('focused-only-json',[1])

    key('Down')
    right_focus=wait('ordinary-navigation-preserves-multi-selection',lambda d:view(d,two,paths[2]))
    key('ctrl+c')
    wait('control-c-copies-selected-diagnostics',lambda d:view(d,two,paths[2]))
    structured('selected-json',[0,2])

    click(right_focus['filterBounds'])
    type_text('E0308')
    key('ctrl+a')
    key('ctrl+c')
    wait('filter-control-c-keeps-filter-focus',
         lambda d:view(d,two) and d['filterText']=='E0308' and d['filterFocused'])
    plain('filter-text','E0308')

    assert original==_files(workspace)[0]
    report.update(kind='problemsContextCopy',sourceSha256=original,clipboardReadback=readback,
                  rawDiagnostics=published['diagnostics'],otherRawDiagnostics=published['otherDiagnostics'])


def restore(*args):
    raise AssertionError('Context menu fixture starts in a fresh profile')
