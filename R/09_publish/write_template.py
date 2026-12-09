"""Fill a COPY of the extraction template with harmonised rows, at file level.

    python -I write_template.py <template.xlsx> <general.csv> <interventions.csv> <out.xlsx>

The template's tables (tbl_project_general, tbl_intervention) are filled from
row 2 down, in the template's own column order (the CSV columns are matched by
header name; CSV columns that are not template columns are ignored). The rest
of the workbook is copied byte for byte: the readme, the lists, the actor and
location registers, the dropdowns, the threaded comments, the custom XML.
openpyxl and openxlsx both lose parts of this template when they save it,
which is why this writes the XML directly.

  * calculated columns (budget_total_USD, disbursed_USD, project_title,
    project_lead, result_scope, result_seq) get the table's own formula on
    every row; calcChain.xml is dropped and the workbook recalculates on open
  * each table's range grows to cover the rows written
  * numbers go in as numbers in numeric columns (years, counts, money,
    values), everything else as text
The template file itself is never written to.
"""
import csv, io, re, shutil, sys, zipfile
from xml.sax.saxutils import escape

NUMERIC = {
    "tbl_project_general": {"publication_year", "start_year", "closure_year", "location_count",
                            "budget_total", "disbursed", "budget_year", "exchange_rate_to_USD",
                            "budget_share_africa_agri", "evidence_depth"},
    "tbl_intervention": {"result_value", "baseline_value", "target_value", "result_year", "evidence_depth"},
}
NUM_RX = re.compile(r"^-?[0-9]+(\.[0-9]+)?$")


def col_letter(n):
    s = ""
    while n:
        n, r = divmod(n - 1, 26)
        s = chr(65 + r) + s
    return s


def col_index(letters):
    n = 0
    for ch in letters:
        n = n * 26 + ord(ch) - 64
    return n


def read_csv(p):
    with io.open(p, encoding="utf-8-sig", newline="") as fh:
        return list(csv.DictReader(fh))


def main(template, general_csv, int_csv, out):
    # read the template in place (read only); no temporary copy, whose deletion
    # Windows can hold up for minutes while a scanner has the file open
    zin = zipfile.ZipFile(template)
    names = zin.namelist()
    files = {n: zin.read(n) for n in names}
    zin.close()

    # which sheet holds which table
    wb_rels = files["xl/_rels/workbook.xml.rels"].decode("utf-8")
    sheet_tables = {}
    for n in names:
        m = re.match(r"xl/worksheets/_rels/(sheet\d+\.xml)\.rels$", n)
        if not m:
            continue
        for tgt in re.findall(r'Target="\.\./tables/(table\d+\.xml)"', files[n].decode("utf-8")):
            tx = files["xl/tables/" + tgt].decode("utf-8")
            tname = re.search(r'<table [^>]*name="([^"]+)"', tx).group(1)
            sheet_tables[tname] = ("xl/worksheets/" + m.group(1), "xl/tables/" + tgt)

    data = {"tbl_project_general": read_csv(general_csv), "tbl_intervention": read_csv(int_csv)}
    for tname, rows in data.items():
        sheet_p, table_p = sheet_tables[tname]
        tx = files[table_p].decode("utf-8")
        cols = re.findall(r'<tableColumn [^>]*name="([^"]+)"[^>]*?(?:/>|>(.*?)</tableColumn>)', tx, re.S)
        headers = [c[0] for c in cols]
        formulas = {}
        for name, inner in cols:
            fm = re.search(r"<calculatedColumnFormula>(.*?)</calculatedColumnFormula>", inner or "", re.S)
            if fm:
                formulas[name] = fm.group(1)        # already XML-escaped in the table part
        sx = files[sheet_p].decode("utf-8")
        head, body, tail = re.match(r"(.*<sheetData>)(.*)(</sheetData>.*)", sx, re.S).groups()
        # a row is either self-closing or runs to its own </row>; the lazy
        # attribute match stops a self-closing row from swallowing the next
        existing = {}
        for m in re.finditer(r"<row\b[^>]*?(?:/>|>.*?</row>)", body, re.S):
            existing[int(re.search(r'\br="(\d+)"', m.group(0)).group(1))] = m.group(0)
        # the style of each column, from row 2 of the template (blank otherwise)
        style = {}
        if 2 in existing:
            for ref, attrs in re.findall(r'<c r="([A-Z]+)2"([^>]*?)(?:/>|>)', existing[2]):
                s = re.search(r's="(\d+)"', attrs)
                if s:
                    style[ref] = s.group(1)
        row1_tag = re.match(r"<row [^>]*?>", existing[1]).group(0)
        spans = re.search(r'spans="([^"]+)"', row1_tag)
        last_row = 1 + max(1, len(rows))
        new_rows = {}
        for k in range(max(1, len(rows))):
            r = k + 2
            rec = rows[k] if k < len(rows) else {}
            cells = []
            for j, h in enumerate(headers, start=1):
                ref = "%s%d" % (col_letter(j), r)
                st = ' s="%s"' % style[col_letter(j)] if col_letter(j) in style else ""
                if h in formulas:
                    cells.append('<c r="%s"%s t="str"><f>%s</f></c>' % (ref, st, formulas[h]))
                    continue
                v = (rec.get(h) or "").strip()
                if not v:
                    if st:
                        cells.append('<c r="%s"%s/>' % (ref, st))
                    continue
                if h in NUMERIC[tname] and NUM_RX.match(v):
                    cells.append('<c r="%s"%s><v>%s</v></c>' % (ref, st, v))
                else:
                    v = v[:32000]
                    cells.append('<c r="%s"%s t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>' % (ref, st, escape(v)))
            new_rows[r] = '<row r="%d"%s>%s</row>' % (r, ' spans="%s"' % spans.group(1) if spans else "", "".join(cells))
        # keep row 1 and every template row below the data; data rows replace
        order = sorted(set(existing) | set(new_rows))
        body2 = "".join(new_rows[r] if r in new_rows else existing[r] for r in order)
        sx2 = head + body2 + tail
        last_col = col_letter(len(headers))
        dim = re.search(r'<dimension ref="([A-Z]+)1:([A-Z]+)(\d+)"', sx2)
        if dim:
            maxr = max(int(dim.group(3)), last_row)
            sx2 = sx2.replace(dim.group(0), '<dimension ref="A1:%s%d"' % (
                dim.group(2) if col_index(dim.group(2)) > col_index(last_col) else last_col, maxr))
        files[sheet_p] = sx2.encode("utf-8")
        ref = "A1:%s%d" % (last_col, last_row)
        tx = re.sub(r'(<table [^>]*?ref=")[^"]+(")', r"\g<1>%s\g<2>" % ref, tx, count=1)
        tx = re.sub(r'(<autoFilter [^>]*?ref=")[^"]+(")', r"\g<1>%s\g<2>" % ref, tx, count=1)
        files[table_p] = tx.encode("utf-8")
        print("%s: %d row(s) written, range %s" % (tname, len(rows), ref))

    # the calculation chain lists the old formula cells; Excel rebuilds it
    if "xl/calcChain.xml" in files:
        del files["xl/calcChain.xml"]
        ct = files["[Content_Types].xml"].decode("utf-8")
        ct = re.sub(r'<Override [^>]*PartName="/xl/calcChain.xml"[^>]*/>', "", ct)
        files["[Content_Types].xml"] = ct.encode("utf-8")
        wb_rels = re.sub(r'<Relationship [^>]*Target="calcChain.xml"[^>]*/>', "", wb_rels)
        files["xl/_rels/workbook.xml.rels"] = wb_rels.encode("utf-8")
    wbx = files["xl/workbook.xml"].decode("utf-8")
    wbx = re.sub(r"<calcPr([^>]*?)/>", lambda m: "<calcPr%s fullCalcOnLoad=\"1\"/>" % re.sub(r'\s*fullCalcOnLoad="[^"]*"', "", m.group(1)), wbx, count=1)
    files["xl/workbook.xml"] = wbx.encode("utf-8")

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zout:
        for n in names:
            if n in files:
                zout.writestr(n, files[n])
    print("written:", out)


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
