"""
Repair the actor codes that Excel turned into dates.

The 11 November 2026 template renumbered actor codes onto ISO3 prefixes.
Morocco moved from MOR to MAR, and MAR is also an English month abbreviation,
so Excel parsed every one of those 61 entries as a date on the way in:

    MAR1  .. MAR31   ->  1 .. 31 March 2026      (numFmtId 16, "d-mmm")
    MAR32 .. MAR62   ->  1 March 1932 .. 1962    (numFmtId 17, "mmm-yy")

The dropdown lst_actor_code reads actor_codes!$C, so those actors cannot be
picked and any lookup on them fails.

Two independent readings of each damaged cell have to agree before it is
rewritten:

  1. the stored date, which is what Excel made of the text that was typed.
     Excel prefers a day over a year, so a value in March 2026 carries its
     number in the day, and any other year carries it in the last two digits.
  2. actor_code_old in column D, which still holds the pre-renumbering code.

If the two disagree on a row, nothing is written at all. There is no fallback
and nothing is inferred: a row the evidence does not settle is reported and
the run stops.

The workbook is edited as a zip. Only xl/worksheets/sheet6.xml is rebuilt;
every other part is copied byte for byte, so the threaded comments, the
persons part, the 233 KB of hyperlink relationships on actor_codes, the web
extensions, the tables, the custom XML and the printer settings all survive.
openpyxl and openxlsx both rebuild a workbook from their own model and drop
those parts, so neither is used to write.

Usage:
    python -I fix_actor_code_dates.py            (writes next to the source)
    python -I fix_actor_code_dates.py IN.xlsx OUT.xlsx
"""

import datetime
import os
import re
import shutil
import sys
import zipfile

import openpyxl

TEMPLATE_DIR = os.path.join(
    os.path.expanduser("~"),
    "OneDrive - CGIAR", "WP2_Evidence Synthesis", "Grey Literature", "02_Template")
DEFAULT_IN = os.path.join(
    TEMPLATE_DIR,
    "Evidence Synthesis_Grey Literature_African Agriculture Adaptation_"
    "updated-template_11Nov2026.xlsx")
DEFAULT_OUT = os.path.join(
    TEMPLATE_DIR,
    "Evidence Synthesis_Grey Literature_African Agriculture Adaptation_"
    "updated-template_11Nov2026_actorcodes-fixed.xlsx")

SHEET = "actor_codes"
CODE_COL = "C"          # actor_code
OLD_COL = "D"           # actor_code_old
NEW_PREFIX = "MAR"      # Morocco, ISO 3166-1 alpha-3
OLD_PREFIX = "MOR"
ENTRY_YEAR = 2026       # the year the codes were typed in


class Stop(Exception):
    pass


def sheet_part(z):
    """Resolve the worksheet part that holds actor_codes."""
    wbx = z.read("xl/workbook.xml").decode("utf-8")
    rels = z.read("xl/_rels/workbook.xml.rels").decode("utf-8")
    relmap = dict(re.findall(r'Id="([^"]+)"[^>]*Target="([^"]+)"', rels))
    for m in re.finditer(r'<sheet[^>]*name="([^"]+)"[^>]*r:id="([^"]+)"', wbx):
        if m.group(1) == SHEET:
            return "xl/" + relmap[m.group(2)].lstrip("/").replace("\\", "/")
    raise Stop("no sheet named %s in the workbook" % SHEET)


def number_from_date(d):
    """The number Excel swallowed. Day if it landed in the entry year, else
    the last two digits of the year."""
    if d.month != 3:
        raise Stop("date %s is not in March, so it did not come from %s"
                   % (d, NEW_PREFIX))
    if d.year == ENTRY_YEAR:
        return d.day
    if d.day != 1:
        raise Stop("date %s has a day other than 1 outside %d"
                   % (d, ENTRY_YEAR))
    return d.year % 100


def number_from_old(code):
    m = re.match(r"^%s(\d+)$" % OLD_PREFIX, str(code).strip())
    if not m:
        raise Stop("actor_code_old %r is not %sn" % (code, OLD_PREFIX))
    return int(m.group(1))


def read_damage(path):
    """Every date-valued cell in the code column, with the code each one
    stands for. Read only; openpyxl never writes here."""
    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    try:
        ws = wb[SHEET]
        ci = openpyxl.utils.column_index_from_string(CODE_COL)
        oi = openpyxl.utils.column_index_from_string(OLD_COL)
        existing = set()
        damaged = []
        for n, row in enumerate(
                ws.iter_rows(min_row=2, max_col=max(ci, oi), values_only=True), 2):
            code = row[ci - 1]
            if isinstance(code, (datetime.datetime, datetime.date)):
                damaged.append((n, code, row[oi - 1]))
            elif code not in (None, ""):
                existing.add(str(code).strip())
    finally:
        wb.close()

    fixes = {}
    for rownum, when, old in damaged:
        if isinstance(when, datetime.datetime):
            when = when.date()
        from_date = number_from_date(when)
        from_old = number_from_old(old)
        if from_date != from_old:
            raise Stop(
                "row %d: the date says %s%d, actor_code_old says %s%d. "
                "The two readings disagree, so nothing was written."
                % (rownum, NEW_PREFIX, from_date, NEW_PREFIX, from_old))
        fixes[rownum] = "%s%d" % (NEW_PREFIX, from_date)
    return fixes, existing


def rewrite_cells(xml, fixes):
    """Replace each damaged cell with an inline string carrying no style, so
    it matches the untouched codes above and below it. sharedStrings.xml is
    left alone."""
    for rownum, code in sorted(fixes.items()):
        ref = "%s%d" % (CODE_COL, rownum)
        pat = re.compile(r'<c r="%s"([^>]*)>(<v>[^<]*</v>)</c>' % ref)
        found = pat.findall(xml)
        if len(found) != 1:
            raise Stop("cell %s: expected 1 match in the sheet XML, found %d"
                       % (ref, len(found)))
        attrs = found[0][0]
        if 't="' in attrs:
            raise Stop("cell %s already carries a type attribute: %r"
                       % (ref, attrs))
        if not re.search(r's="\d+"', attrs):
            raise Stop("cell %s carries no style, so it is not a date cell: %r"
                       % (ref, attrs))
        new = '<c r="%s" t="inlineStr"><is><t>%s</t></is></c>' % (ref, code)
        xml = pat.sub(lambda m, n=new: n, xml, count=1)
    return xml


def write_workbook(src, dst, part, xml):
    """Copy every part byte for byte, swapping in the one rebuilt sheet."""
    data = xml.encode("utf-8")
    with zipfile.ZipFile(src) as zin:
        infos = zin.infolist()
        payload = {i.filename: zin.read(i.filename) for i in infos}
    if part not in payload:
        raise Stop("part %s is not in the source workbook" % part)
    payload[part] = data
    tmp = dst + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for i in infos:
            zout.writestr(i, payload[i.filename])
    shutil.move(tmp, dst)
    return len(infos)


def verify(src, dst, fixes, existing):
    import xml.etree.ElementTree as ET

    with zipfile.ZipFile(src) as a, zipfile.ZipFile(dst) as b:
        na, nb = set(a.namelist()), set(b.namelist())
        if na != nb:
            raise Stop("part list changed: lost %s, added %s"
                       % (sorted(na - nb), sorted(nb - na)))
        changed = [n for n in sorted(na) if a.read(n) != b.read(n)]
        part = sheet_part(a)
        if changed != [part]:
            raise Stop("expected only %s to change, got %s" % (part, changed))
        ET.fromstring(b.read(part))          # well-formed

    wb = openpyxl.load_workbook(dst, read_only=True, data_only=True)
    try:
        ws = wb[SHEET]
        ci = openpyxl.utils.column_index_from_string(CODE_COL)
        seen, dates, codes = {}, 0, 0
        for n, row in enumerate(
                ws.iter_rows(min_row=2, max_col=ci, values_only=True), 2):
            v = row[ci - 1]
            if isinstance(v, (datetime.datetime, datetime.date)):
                dates += 1
            if v in (None, ""):
                continue
            codes += 1
            seen.setdefault(str(v).strip(), []).append(n)
    finally:
        wb.close()

    if dates:
        raise Stop("%d date cells still in column %s" % (dates, CODE_COL))
    for rownum, code in fixes.items():
        if seen.get(code, [None])[0] != rownum:
            raise Stop("row %d does not read back as %s" % (rownum, code))
    dupes = {k: v for k, v in seen.items() if len(v) > 1}
    if dupes:
        raise Stop("the repair created duplicate codes: %s"
                   % sorted(dupes.items())[:5])
    return codes, len(existing) + len(fixes)


def main(argv):
    src = argv[1] if len(argv) > 1 else DEFAULT_IN
    dst = argv[2] if len(argv) > 2 else DEFAULT_OUT
    print("in :", src)
    print("out:", dst)

    fixes, existing = read_damage(src)
    if not fixes:
        print("no date-valued cells in column %s; nothing to do" % CODE_COL)
        return 0
    rows = sorted(fixes)
    print("damaged cells: %d, rows %d-%d" % (len(fixes), rows[0], rows[-1]))
    print("codes restored: %s .. %s"
          % (fixes[rows[0]], fixes[rows[-1]]))
    clash = sorted(set(fixes.values()) & existing)
    if clash:
        raise Stop("restored codes already exist elsewhere: %s" % clash)

    with zipfile.ZipFile(src) as z:
        part = sheet_part(z)
        xml = z.read(part).decode("utf-8")
    out = rewrite_cells(xml, fixes)
    n = write_workbook(src, dst, part, out)
    print("parts copied:", n, "   rebuilt:", part)

    codes, expected = verify(src, dst, fixes, existing)
    print("verified: %d actor codes, no dates, no duplicates" % codes)
    if codes != expected:
        print("note: expected %d codes, counted %d" % (expected, codes))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Stop as e:
        sys.stderr.write("STOPPED: %s\n" % e)
        sys.exit(1)
