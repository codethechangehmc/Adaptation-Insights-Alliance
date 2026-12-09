"""
Repair the data-validation rules in the 11 November 2026 template.

Four faults, all found by reading the rules out of the workbook and all
confirmed in Excel before being touched:

1. Stale rules survived the rebuild. 20 columns carry a list rule whose
   source list no longer exists, so the rule reads #REF! and the dropdown is
   empty. The correct rules sit on row 2 and the Excel table copies them down
   as rows are added, but only as far as the stale rules begin. Measured:
   rows 3-5 of project_data_general inherit correctly, row 6 onward keeps the
   broken rule; on project_intervention-specific the break starts at row 4,
   the third result anyone enters.

2. A "0,1,2" list sits on GESI_intervention (intervention sheet, column R)
   from row 4 down. That is the evidence_depth rule on a free-text field.

3. The 14 fields the readme documents as "dropdown, multiple allowed" are
   plain list rules with the default Stop alert, so the semicolon-separated
   combinations the readme tells extractors to enter are rejected. Measured
   in Excel: 'smallholder farmer' satisfies the rule, 'smallholder farmer;
   women; youth' does not. The author already solved this for currency by
   setting an Information alert.

4. actor_codes!C has no rule and is formatted General, which is how 61
   Moroccan codes became dates when MOR was renumbered to MAR.

What this script does:

  - deletes every rule that reads #REF!, and every rule that covers no row 2
    (rules left behind on header cells and on bands of rows in the middle of
    a sheet)
  - rewrites every surviving rule to cover its whole column, so the rules no
    longer depend on the table copying them downwards
  - turns the error alert off on the 14 multiple-value fields, which leaves
    the dropdown in place as a picker and lets a typed combination through
  - formats actor_codes!C as Text

It changes no cell value, no list, no header and no formula. The workbook is
edited as a zip, so the threaded comments, the hyperlinks, the tables, the
persons part and the custom XML are copied through untouched.

Usage:
    python -I fix_template_dropdowns.py [IN.xlsx] [OUT.xlsx]
"""

import os
import re
import shutil
import sys
import zipfile
import xml.etree.ElementTree as ET

import openpyxl
from openpyxl.utils import get_column_letter, range_boundaries

TEMPLATE_DIR = os.path.join(
    os.path.expanduser("~"),
    "OneDrive - CGIAR", "WP2_Evidence Synthesis", "Grey Literature", "02_Template")
STEM = ("Evidence Synthesis_Grey Literature_African Agriculture Adaptation_"
        "updated-template_11Nov2026")
DEFAULT_IN = os.path.join(TEMPLATE_DIR, STEM + "_actorcodes-fixed.xlsx")
DEFAULT_OUT = os.path.join(TEMPLATE_DIR, STEM + "_fixed.xlsx")

SHEETS = ("project_data_general", "project_intervention-specific",
          "location_codes", "actor_codes")
LAST_ROW = 1048576

# The fields the readme marks "dropdown, multiple allowed".
MULTI = {
    "project_data_general": "I T V W AK AM AN".split(),
    "project_intervention-specific": "E F O P Q AG AI".split(),
}
# The column that has already been corrupted once by Excel's type guessing.
AS_TEXT = {"actor_codes": ["C"]}


class Stop(Exception):
    pass


def sheet_parts(z):
    wbx = z.read("xl/workbook.xml").decode("utf-8")
    rels = z.read("xl/_rels/workbook.xml.rels").decode("utf-8")
    relmap = dict(re.findall(r'Id="([^"]+)"[^>]*Target="([^"]+)"', rels))
    out = {}
    for m in re.finditer(r'<sheet[^>]*name="([^"]+)"[^>]*r:id="([^"]+)"', wbx):
        out[m.group(1)] = "xl/" + relmap[m.group(2)].lstrip("/").replace("\\", "/")
    return out


def cols_of(sqref):
    cols, has_row2 = set(), False
    for rng in sqref.split():
        mn, r1, mx, r2 = range_boundaries(rng)
        for ci in range(mn, mx + 1):
            cols.add(ci)
        if r1 <= 2 <= r2:
            has_row2 = True
    return sorted(cols), has_row2


def set_attr(attrs, name, value):
    pat = re.compile(r'\s%s="[^"]*"' % re.escape(name))
    if pat.search(attrs):
        return pat.sub(' %s="%s"' % (name, value), attrs)
    return attrs + ' %s="%s"' % (name, value)


def drop_attr(attrs, name):
    return re.sub(r'\s%s="[^"]*"' % re.escape(name), "", attrs)


def rewrite_validations(xml, sheet, report):
    m = re.search(r"<dataValidations\b[^>]*>.*?</dataValidations>", xml, re.S)
    if not m:
        raise Stop("%s: no dataValidations block" % sheet)
    block = m.group(0)
    els = re.findall(r"<dataValidation\b[^>]*/>|<dataValidation\b[^>]*>.*?</dataValidation>",
                     block, re.S)
    if not els:
        raise Stop("%s: block holds no rules" % sheet)

    kept = []
    for el in els:
        head = re.match(r"<dataValidation\b([^>]*?)(/?)>", el)
        attrs, selfclose = head.group(1), head.group(2) == "/"
        inner = "" if selfclose else el[head.end():el.rindex("</dataValidation>")]
        sq = re.search(r'sqref="([^"]*)"', attrs)
        if not sq:
            raise Stop("%s: a rule has no sqref" % sheet)
        cols, has_row2 = cols_of(sq.group(1))

        if "#REF!" in inner:
            report.append((sheet, "deleted", "#REF! rule on " +
                           ", ".join(get_column_letter(c) for c in cols)))
            continue
        if not has_row2:
            report.append((sheet, "deleted", "rule covering no data row, on " +
                           ", ".join(get_column_letter(c) for c in cols) +
                           " (" + sq.group(1)[:40] + ")"))
            continue

        letters = [get_column_letter(c) for c in cols]
        new_sq = " ".join("%s2:%s%d" % (L, L, LAST_ROW) for L in letters)
        attrs = set_attr(attrs, "sqref", new_sq)

        multi = [L for L in letters if L in MULTI.get(sheet, [])]
        if multi:
            if len(multi) != len(letters):
                raise Stop("%s: rule spans both multi and single columns: %s"
                           % (sheet, letters))
            attrs = set_attr(attrs, "showErrorMessage", "0")
            for a in ("errorStyle", "errorTitle", "error"):
                attrs = drop_attr(attrs, a)
            report.append((sheet, "alert off", ", ".join(letters) +
                           " (multiple values allowed)"))

        kept.append("<dataValidation%s>%s</dataValidation>" % (attrs, inner)
                    if inner else "<dataValidation%s/>" % attrs)

    report.append((sheet, "extended", "%d rules now cover rows 2-%d of their column"
                   % (len(kept), LAST_ROW)))
    new_block = ('<dataValidations count="%d">%s</dataValidations>'
                 % (len(kept), "".join(kept)))
    return xml[:m.start()] + new_block + xml[m.end():]


def add_text_style(styles, report):
    """Append a Text (numFmtId 49) cell format and return its index."""
    m = re.search(r'<cellXfs count="(\d+)">(.*?)</cellXfs>', styles, re.S)
    if not m:
        raise Stop("styles.xml has no cellXfs")
    count = int(m.group(1))
    for i, xf in enumerate(re.findall(r"<xf [^>]*/>|<xf [^>]*>.*?</xf>", m.group(2), re.S)):
        if 'numFmtId="49"' in xf:
            report.append(("styles.xml", "reused", "existing Text format at index %d" % i))
            return styles, i
    new = ('<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0"'
           ' applyNumberFormat="1"/>')
    styles = (styles[:m.start()] +
              '<cellXfs count="%d">%s%s</cellXfs>' % (count + 1, m.group(2), new) +
              styles[m.end():])
    report.append(("styles.xml", "added", "Text number format at index %d" % count))
    return styles, count


def format_column_as_text(xml, sheet, letter, xf, report):
    ci = openpyxl.utils.column_index_from_string(letter)
    pat = re.compile(r'<col ([^>]*?)min="%d" ([^>]*?)max="%d"([^>]*?)/>' % (ci, ci))
    hits = pat.findall(xml)
    if len(hits) != 1:
        raise Stop("%s: expected one <col> covering only column %s, found %d"
                   % (sheet, letter, len(hits)))
    def repl(m):
        a = "<col %smin=\"%d\" %smax=\"%d\"%s" % (m.group(1), ci, m.group(2), ci, m.group(3))
        # CT_Col takes style; customFormat belongs to CT_Row, not here.
        a = drop_attr(a, "style")
        return a + ' style="%d"/>' % xf
    xml = pat.sub(repl, xml, count=1)
    report.append((sheet, "format", "column %s set to Text" % letter))
    return xml


def verify(src, dst, changed_parts):
    with zipfile.ZipFile(src) as a, zipfile.ZipFile(dst) as b:
        if set(a.namelist()) != set(b.namelist()):
            raise Stop("the part list changed")
        differ = [n for n in sorted(a.namelist()) if a.read(n) != b.read(n)]
        if set(differ) != set(changed_parts):
            raise Stop("unexpected parts changed: %s" % sorted(set(differ) ^ set(changed_parts)))
        for n in differ:
            ET.fromstring(b.read(n))
        for n in b.namelist():
            if n.startswith("xl/worksheets/") and b"#REF!" in b.read(n):
                raise Stop("#REF! still present in %s" % n)

    wb = openpyxl.load_workbook(dst)
    try:
        for sheet in SHEETS:
            ws = wb[sheet]
            live2, live_deep = {}, {}
            for d in ws.data_validations.dataValidation:
                for rng in str(d.sqref).split():
                    mn, r1, mx, r2 = range_boundaries(rng)
                    for ci in range(mn, mx + 1):
                        if r1 <= 2 <= r2:
                            live2[ci] = d
                        if r1 <= 100000 <= r2:
                            live_deep[ci] = d
            for ci, d in live2.items():
                if live_deep.get(ci) is not d:
                    raise Stop("%s column %s: row 2 and row 100000 differ"
                               % (sheet, get_column_letter(ci)))
            for L in MULTI.get(sheet, []):
                ci = openpyxl.utils.column_index_from_string(L)
                d = live2.get(ci)
                if d is None or d.showErrorMessage:
                    raise Stop("%s!%s still raises an error alert" % (sheet, L))
        return {s: len(wb[s].data_validations.dataValidation) for s in SHEETS}
    finally:
        wb.close()


def main(argv):
    src = argv[1] if len(argv) > 1 else DEFAULT_IN
    dst = argv[2] if len(argv) > 2 else DEFAULT_OUT
    if not os.path.exists(src):
        raise Stop("input not found: %s" % src)
    print("in :", src)
    print("out:", dst)

    with zipfile.ZipFile(src) as z:
        parts = sheet_parts(z)
        payload = {i.filename: z.read(i.filename) for i in z.infolist()}
        infos = z.infolist()

    report, changed = [], set()
    styles = payload["xl/styles.xml"].decode("utf-8")
    styles, xf = add_text_style(styles, report)

    for sheet in SHEETS:
        part = parts[sheet]
        xml = payload[part].decode("utf-8")
        xml = rewrite_validations(xml, sheet, report)
        for L in AS_TEXT.get(sheet, []):
            xml = format_column_as_text(xml, sheet, L, xf, report)
        payload[part] = xml.encode("utf-8")
        changed.add(part)
    payload["xl/styles.xml"] = styles.encode("utf-8")
    changed.add("xl/styles.xml")

    tmp = dst + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for i in infos:
            zout.writestr(i, payload[i.filename])
    shutil.move(tmp, dst)

    print()
    for sheet, what, detail in report:
        print("  %-30s %-10s %s" % (sheet, what, detail))

    counts = verify(src, dst, changed)
    print()
    print("verified: no #REF! left, every rule covers its whole column,")
    print("          multiple-value fields accept typed combinations")
    for s, n in counts.items():
        print("  %-30s %d rules" % (s, n))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Stop as e:
        sys.stderr.write("STOPPED: %s\n" % e)
        sys.exit(1)
