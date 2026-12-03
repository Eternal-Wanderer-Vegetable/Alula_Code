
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


def _rows(d):
    return {(r['groupKey'],r['file'],r['severity'],r['code'],r['source'])
            for r in d['tableRows']}


def _table(d,query,expected):
    return (d['panelTab']==0 and not d['panelCollapsed'] and d['filterText']==query
            and d['tableRole']=='table' and d['tableLabel']=='诊断表格'
            and d['columnLabels']==['代码','消息','文件','来源']
            and d['roles'].get('columnHeader',0)==5
            and d['modeTooltip']=='显示为树' and d['modeBounds'] and not d['collapseAllBounds']
            and not d['groupHeaders'] and not d['problemRows']
            and _rows(d)==expected and len(d['tableRows'])==len(expected)
            and all(r['canOpen'] and r['message'].startswith('mismatched types')
                    and r['bounds'] for r in d['tableRows']))


def resource_uri(path):
    uri = path.resolve().as_uri()
    if os.name == "nt" and uri[9:10] == ":":
        return uri[:8] + uri[8].lower() + uri[9:]
    return uri


def expected_rows(workspace):
    expected={
        ('problems-file-group-'+resource_uri(workspace/'src/left/other.rs'),'src/left/other.rs [Ln 1, Col 33]','错误','E0308','rustc'),
        ('problems-file-group-'+resource_uri(workspace/'src/left/other.rs'),'src/left/other.rs [Ln 2, Col 27]','错误','E0308','rustc'),
        ('problems-file-group-'+resource_uri(workspace/'src/right/other.rs'),'src/right/other.rs [Ln 1, Col 36]','错误','E0308','rustc'),
    }
    filtered={x for x in expected if x[1]=='src/left/other.rs [Ln 1, Col 33]'}
    return expected, filtered



def _near(left,right,tolerance=2.0):
    return abs(left-right)<tolerance


def _widths(d):
    return [b[2]-b[0] for b in d['headerCells']]


def _same_widths(left,right):
    return all(_near(a,b,.05) for a,b in zip(_widths(left),_widths(right),strict=True))


def _geometry(d):
    header=d['headerCells']
    if len(header)!=5 or set(d['columnSashes'])!={'0','1','2'}:
        return False
    if not _near(_widths(d)[0],36,.05) or not all(
        width+0.01>=floor for width,floor in zip(_widths(d)[1:],[100,120,120,100],strict=True)):
        return False
    if not all(_near(column[2],next_column[0],.05)
               for column,next_column in zip(header,header[1:])):
        return False
    if not all(_near((rect[0]+rect[2])/2,header[int(index)+1][2],.05)
               for index,rect in d['columnSashes'].items()):
        return False
    return all(len(row['cells'])==5 and all(
        _near(cell[0],head[0],.05) and _near(cell[2],head[2],.05)
        for cell,head in zip(row['cells'],header,strict=True)) for row in d['tableRows'])


def accept(observe,key,click,drag,type_text,workspace,report):
    _EXPECTED,_FILTERED=expected_rows(workspace)
    original,texts=_files(workspace)

    def wait(name,predicate):
        d=observe(name,until=predicate)
        assert predicate(d),(name,d)
        return d

    def doc(d,i=3,selection=[7,7]):
        return _document(d,i,texts,selection)

    def marker_loaded(d):
        for name,count in (('diagnostics',2),('otherDiagnostics',1)):
            markers=[m for m in d[name] or [] if m['severity']==1 and m['documentVersion']==1]
            if len(markers)!=count or any(m.get('code')!='E0308' or m['source']!='rustc' for m in markers):
                return False
        return not d['cleanDiagnostics']

    def tree(d,groups,expanded,query=''):
        return (d['panelTab']==0 and not d['panelCollapsed'] and d['modeTooltip']=='显示为表格'
                and d['modeBounds'] and d['collapseAllBounds'] and not d['tableRole']
                and d['filterText']==query and len(d['groupHeaders'])==groups
                and all(g['expanded']==expanded for g in d['groupHeaders']))

    initial=wait('ready',lambda d:_document(d,3,texts) and d['panelCollapsed'])
    if os.name!='nt' and initial['editorBounds']:
        click(initial['editorBounds'])
    key('ctrl+g')
    type_text('1:8')
    key('Return')
    wait('editor-caret-established',lambda d:doc(d) and d['editorFocused'])
    key('F1')
    type_text('rust-analyzer')
    key('Return')
    published=wait('provider-ready-with-lsp-code',lambda d:doc(d) and marker_loaded(d))
    key('ctrl+shift+m')
    start=wait('default-tree-has-mode-button',lambda d:doc(d) and tree(d,2,True)
               and len(d['problemRows'])==3)
    click(start['collapseAllBounds'])
    wait('both-file-groups-collapsed-before-switch',lambda d:doc(d) and tree(d,2,False)
         and not d['problemRows'])
    key('ctrl+f')
    wait('filter-has-focus-before-view-switch',lambda d:doc(d) and d['filterFocused'])
    type_text('u32')
    filtered=wait('tree-filter-matches-one-collapsed-group',lambda d:doc(d) and tree(d,1,False,'u32')
                  and d['filterCount']=='1 / 3' and not d['problemRows'])
    click(filtered['modeBounds'])
    table=wait('filtered-table-shows-diagnostic-from-collapsed-group',lambda d:doc(d)
               and _table(d,'u32',_FILTERED) and d['filterCount']=='1 / 3' and d['clearFilterBounds'])
    click(table['clearFilterBounds'])
    flat=wait('flat-table-shows-all-three-markers',lambda d:doc(d) and _table(d,'',_EXPECTED)
              and d['filterCount'] is None and d['filterFocused'] and _geometry(d))
    baseline=_widths(flat)

    def table(d):
        return doc(d) and _table(d,'',_EXPECTED) and _geometry(d)

    drag(flat['columnSashes']['0'],76)
    wider=wait('code-drag-resizes-header-and-each-row',lambda d:table(d)
               and _near(_widths(d)[1],baseline[1]+76)
               and _near(_widths(d)[2],baseline[2]-76)
               and all(_near(_widths(d)[i],baseline[i]) for i in (0,3,4)))
    click(wider['columnSashes']['0'])
    single=wait('single-click-keeps-the-dragged-width',lambda d:table(d)
                and _same_widths(d,wider))
    click(single['columnSashes']['0'],double=True)
    reset=wait('double-click-resets-the-code-column',lambda d:table(d) and _same_widths(d,flat))

    drag(reset['columnSashes']['1'],38)
    wider_message=wait('middle-sash-resizes-message-and-file',lambda d:table(d)
                       and _near(_widths(d)[2],baseline[2]+38)
                       and _near(_widths(d)[3],baseline[3]-38)
                       and all(_near(_widths(d)[i],baseline[i]) for i in (0,1,4)))
    click(wider_message['columnSashes']['1'],double=True)
    reset=wait('middle-double-click-restores-the-constrained-default',lambda d:table(d)
               and _same_widths(d,flat))

    drag(reset['columnSashes']['2'],-100)
    wider_source=wait('later-sash-grows-source-and-retains-code',lambda d:table(d)
                      and _near(_widths(d)[1],baseline[1])
                      and _near(_widths(d)[4],baseline[4]+100))
    click(wider_source['columnSashes']['2'],double=True)
    reset_file=wait('later-double-click-resets-its-own-file-column',lambda d:table(d)
                    and _near(_widths(d)[3],baseline[3])
                    and _near(_widths(d)[1],baseline[1]))
    drag(reset_file['columnSashes']['0'],310)
    upper=wait('dragging-beyond-the-code-maximum-is-clamped',lambda d:table(d)
               and _near(_widths(d)[1],300))
    drag(upper['columnSashes']['0'],-300)
    wait('dragging-below-the-code-minimum-is-clamped',lambda d:table(d)
         and _near(_widths(d)[1],100))
    current=observe('resized-table-before-keyboard-entry')
    click(current['filterBounds'])
    wait('resize-preserves-filter-focus-entry',lambda d:table(d) and d['filterFocused'])
    key('ctrl+Down')
    wait('ctrl-down-focuses-first-table-row',lambda d:doc(d) and _table(d,'',_EXPECTED)
         and d['tableRows'][0]['focused'])
    key('End')
    wait('end-focuses-right-file-row-in-table',lambda d:doc(d,4,[35,40]) and _table(d,'',_EXPECTED)
         and d['tableRows'][-1]['focused'] and d['tableRows'][-1]['groupKey']=='problems-file-group-'+resource_uri(workspace/'src/right/other.rs'))
    key('Up')
    wait('up-uses-flat-table-row-order',lambda d:doc(d,3,[71,72]) and _table(d,'',_EXPECTED)
         and d['tableRows'][1]['focused'] and d['tableRows'][1]['file']=='src/left/other.rs [Ln 2, Col 27]')
    key('Down')
    wait('down-returns-to-right-file-row',lambda d:doc(d,4,[35,40]) and _table(d,'',_EXPECTED)
         and d['tableRows'][-1]['focused'])
    key('Return')
    selected=wait('table-enter-opens-utf16-marker-range',lambda d:doc(d,4,[35,40])
                  and d['editorFocused'] and _table(d,'',_EXPECTED))
    click(selected['modeBounds'])
    back=wait('return-to-tree-restores-collapsed-file-groups',lambda d:doc(d,4,[35,40])
              and tree(d,2,False) and not d['problemRows'])
    click(back['modeBounds'])
    wait('return-to-table-restores-flat-rows',lambda d:doc(d,4,[35,40]) and _table(d,'',_EXPECTED)
         and _geometry(d) and _same_widths(d,flat))

    session_file=workspace.parent/'session.json'
    deadline=time.monotonic()+8
    while True:
        payload=session_file.read_bytes()
        try:
            state=json.loads(payload).get('payload',{})
        except json.JSONDecodeError:
            state={}
        if state.get('problemsViewMode')=='table':
            break
        assert time.monotonic()<deadline,'Problems table preference was not persisted'
        time.sleep(.12)
    assert original==_files(workspace)[0]
    report.update(kind='problemsTableResize',sourceSha256=original,
                  rawDiagnostics=published['diagnostics'],otherRawDiagnostics=published['otherDiagnostics'],
                  saved='table',sessionSha256=sha256(payload).hexdigest())


def restore(observe,key,click,drag,type_text,workspace,report):
    _EXPECTED,_FILTERED=expected_rows(workspace)
    original,texts=_files(workspace)

    def wait(name,predicate):
        d=observe(name,until=predicate)
        assert predicate(d),(name,d)
        return d

    initial=wait('restored-session-ready',lambda d:_document(d,4,texts))
    if initial['panelCollapsed'] or initial['panelTab']!=0:
        key('ctrl+shift+m')
    wait('restored-mode-title-before-any-toggle',lambda d:_document(d,4,texts)
         and d['panelTab']==0 and not d['panelCollapsed'] and d['modeTooltip']=='显示为树'
         and not d['collapseAllBounds'])
    key('F1')
    type_text('rust-analyzer')
    key('Return')
    rows=wait('provider-restores-table-rows',lambda d:_document(d,4,texts) and _table(d,'',_EXPECTED))
    click(rows['filterBounds'])
    wait('restored-table-filter-focus',lambda d:_document(d,4,texts) and d['filterFocused'])
    key('ctrl+Down')
    wait('restored-table-keyboard-row-entry',lambda d:_document(d,4,texts)
         and _table(d,'',_EXPECTED) and d['tableRows'][0]['focused'])
    assert original==_files(workspace)[0]
    report.update(kind='problemsTableResizeRestore',sourceSha256=original)
