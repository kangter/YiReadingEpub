#!/usr/bin/env python3
"""Packs the small sample books bundled with the demo app.

Usage: python3 Scripts/make_demo_books.py [assets-dir] [output-dir]
The assets are produced by `swift Scripts/generate_assets.swift build/sample_assets`.
"""

import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "build", "sample_assets")
OUTPUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "Example", "ReadiumOCExample", "Samples")

CHAPTERS = [
    ("chapter1", "桃花源记", [
        "晋太元中，武陵人捕鱼为业。缘溪行，忘路之远近。忽逢桃花林，夹岸数百步，中无杂树，芳草鲜美，落英缤纷。渔人甚异之，复前行，欲穷其林。",
        "林尽水源，便得一山，山有小口，仿佛若有光。便舍船，从口入。初极狭，才通人。复行数十步，豁然开朗。",
        "<img src=\"taohuayuan.jpg\" alt=\"桃花源\"/>",
        "土地平旷，屋舍俨然，有良田、美池、桑竹之属。阡陌交通，鸡犬相闻。其中往来种作，男女衣着，悉如外人。"
        "黄发垂髫<a epub:type=\"noteref\" href=\"#n1\">[1]</a>，并怡然自乐。",
    ], "<aside epub:type=\"footnote\" id=\"n1\"><p>黄发垂髫：指老人和小孩。</p></aside>"),
    ("chapter2", "陋室铭", [
        "山不在高，有仙则名。水不在深，有龙则灵。斯是陋室，惟吾德馨。",
        "苔痕上阶绿，草色入帘青。谈笑有鸿儒，往来无白丁。可以调素琴，阅金经。无丝竹之乱耳，无案牍之劳形。",
        "南阳诸葛庐，西蜀子云亭。孔子云：何陋之有？",
    ], ""),
    ("chapter3", "爱莲说", [
        "水陆草木之花，可爱者甚蕃。晋陶渊明独爱菊。自李唐来，世人甚爱牡丹。",
        "予独爱莲之出淤泥而不染，濯清涟而不妖，中通外直，不蔓不枝，香远益清，亭亭净植，可远观而不可亵玩焉。",
        "予谓菊，花之隐逸者也；牡丹，花之富贵者也；莲，花之君子者也。",
    ] * 6, ""),
]

CONTAINER = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
"""

STYLE = """body { font-family: serif; line-height: 1.6; }
h1 { text-align: center; font-size: 1.5em; margin: 1em 0; }
p { text-indent: 2em; margin: 0.4em 0; }
p.figure { text-indent: 0; text-align: center; }
img { max-width: 100%; }
"""


def xhtml(title, body, viewport=None):
    meta = f'<meta name="viewport" content="{viewport}"/>' if viewport else ""
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">
<head><meta charset="UTF-8"/>{meta}<title>{title}</title><link rel="stylesheet" href="style.css"/></head>
<body>
{body}
</body>
</html>
"""


def write_epub(path, files):
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        archive.writestr("META-INF/container.xml", CONTAINER, compress_type=zipfile.ZIP_DEFLATED)
        for name, data in files:
            archive.writestr("OEBPS/" + name, data, compress_type=zipfile.ZIP_DEFLATED)


def opf(identifier, title, items, spine, fixed=False):
    layout = '<meta property="rendition:layout">pre-paginated</meta>' if fixed else ""
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid" xml:lang="zh-CN">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">{identifier}</dc:identifier>
    <dc:title>{title}</dc:title>
    <dc:creator>ReadiumOC</dc:creator>
    <dc:language>zh-CN</dc:language>
    <meta property="dcterms:modified">2024-01-01T00:00:00Z</meta>
    <meta name="cover" content="cover"/>
    {layout}
  </metadata>
  <manifest>
    {chr(10).join("    " + item for item in items)}
  </manifest>
  <spine toc="ncx">
    {chr(10).join("    " + ref for ref in spine)}
  </spine>
</package>
"""


def nav_files(entries, title):
    nav_items = "\n".join(f'<li><a href="{href}">{label}</a></li>' for href, label in entries)
    nav = xhtml(title, f'<nav epub:type="toc" id="toc"><h1>目录</h1><ol>{nav_items}</ol></nav>')
    points = "\n".join(
        f'<navPoint id="p{i}" playOrder="{i}"><navLabel><text>{label}</text></navLabel><content src="{href}"/></navPoint>'
        for i, (href, label) in enumerate(entries, 1))
    ncx = f"""<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="x"/></head>
  <docTitle><text>{title}</text></docTitle>
  <navMap>{points}</navMap>
</ncx>
"""
    return nav, ncx


def make_reflowable(path):
    title = "古文选读"
    files = [("style.css", STYLE),
             ("cover.jpg", open(os.path.join(ASSETS, "cover.jpg"), "rb").read()),
             ("taohuayuan.jpg", open(os.path.join(ASSETS, "taohuayuan.jpg"), "rb").read())]
    items = ['<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
             '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
             '<item id="css" href="style.css" media-type="text/css"/>',
             '<item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>',
             '<item id="img1" href="taohuayuan.jpg" media-type="image/jpeg"/>']
    spine = []
    entries = []
    for name, chapter_title, paragraphs, notes in CHAPTERS:
        body = f'<section epub:type="chapter"><h1>{chapter_title}</h1>\n'
        for paragraph in paragraphs:
            css = ' class="figure"' if paragraph.startswith("<img") else ""
            body += f"<p{css}>{paragraph}</p>\n"
        body += notes + "</section>"
        files.append((f"{name}.xhtml", xhtml(chapter_title, body)))
        items.append(f'<item id="{name}" href="{name}.xhtml" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="{name}"/>')
        entries.append((f"{name}.xhtml", chapter_title))
    nav, ncx = nav_files(entries, title)
    files += [("nav.xhtml", nav), ("toc.ncx", ncx), ("content.opf", opf("urn:uuid:readiumoc-classical", title, items, spine))]
    write_epub(path, files)


def make_fixed_layout(path):
    title = "固定版式示例"
    files = [("style.css", "html, body { margin: 0; padding: 0; } img { display: block; width: 600px; height: 800px; }"),
             ("cover.jpg", open(os.path.join(ASSETS, "fxl_page1.jpg"), "rb").read())]
    items = ['<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
             '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
             '<item id="css" href="style.css" media-type="text/css"/>',
             '<item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>']
    spine = []
    entries = []
    for index in range(1, 5):
        image = f"page{index}.jpg"
        files.append((image, open(os.path.join(ASSETS, f"fxl_page{index}.jpg"), "rb").read()))
        files.append((f"page{index}.xhtml", xhtml(f"第 {index} 页", f'<img src="{image}" alt="第 {index} 页"/>', "width=600, height=800")))
        items.append(f'<item id="img{index}" href="{image}" media-type="image/jpeg"/>')
        items.append(f'<item id="page{index}" href="page{index}.xhtml" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="page{index}"/>')
        entries.append((f"page{index}.xhtml", f"第 {index} 页"))
    nav, ncx = nav_files(entries, title)
    files += [("nav.xhtml", nav), ("toc.ncx", ncx), ("content.opf", opf("urn:uuid:readiumoc-fxl", title, items, spine, fixed=True))]
    write_epub(path, files)


def make_comic(path):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as archive:
        for index in range(1, 7):
            name = f"comic_{index:02d}.jpg"
            archive.write(os.path.join(ASSETS, name), name)


TEXT_VOLUMES = [
    ("第一卷 春", [
        ("第一章 山居", [
            "山中无历日，寒尽不知年。我在这座山里住下，已经是第三个春天了。",
            "屋后有一片竹林，清晨起来，雾气还没有散，竹叶上挂着露水，一碰便簌簌地落下来。",
            "山下的村子里有人家养蜂，春天一到，满山的油菜花都开了，蜜蜂嗡嗡地飞来飞去。",
        ] * 8),
        ("第二章 访友", [
            "友人自城中来，带了一包新茶。我们坐在檐下，煮水烹茶，说些不相干的闲话。",
            "他说城里的日子越来越快，人人都像赶路一样。我说山里的日子越来越慢，慢得连云都不愿意动。",
        ] * 10),
    ]),
    ("第二卷 夏", [
        ("第三章 听雨", [
            "夏天的雨来得急，去得也快。前一刻还是烈日当空，后一刻便是大雨倾盆。",
            "我喜欢坐在窗前听雨，雨打芭蕉的声音，比任何音乐都好听。",
        ] * 10),
        ("第四章 夜话", [
            "夏夜的山里很凉快，萤火虫在草丛里一闪一闪，像是天上的星星落到了地上。",
            "村里的老人摇着蒲扇，讲起从前的故事，孩子们围坐在一旁，听得入了神。",
        ] * 10),
    ]),
]


def make_text(path):
    """Chinese novel in GB18030, with a table of contents block, volumes and chapters."""
    lines = ["《山居杂记》", "", "作者：ReadiumOC", "", "目录"]
    for _, chapters in TEXT_VOLUMES:
        lines += [title for title, _ in chapters]
    lines.append("")
    for volume, chapters in TEXT_VOLUMES:
        lines += [volume, ""]
        for title, paragraphs in chapters:
            lines += [title, ""] + ["\u3000\u3000" + p for p in paragraphs] + [""]
    lines += ["后记", "", "\u3000\u3000这些文字记于山中，聊以自娱。"]
    with open(path, "wb") as output:
        output.write("\r\n".join(lines).encode("gb18030"))


W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' \
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


def w_paragraph(runs, style=None, num=None, align=None):
    props = ""
    if style:
        props += f'<w:pStyle w:val="{style}"/>'
    if num:
        props += f'<w:numPr><w:ilvl w:val="{num[1]}"/><w:numId w:val="{num[0]}"/></w:numPr>'
    if align:
        props += f'<w:jc w:val="{align}"/>'
    return f"<w:p>{'<w:pPr>' + props + '</w:pPr>' if props else ''}{runs}</w:p>"


def w_run(text, bold=False, italic=False, underline=False):
    props = ("<w:b/>" if bold else "") + ("<w:i/>" if italic else "") + ('<w:u w:val="single"/>' if underline else "")
    return f'<w:r>{"<w:rPr>" + props + "</w:rPr>" if props else ""}<w:t xml:space="preserve">{text}</w:t></w:r>'


def w_cell(text, span=1, merge=None):
    props = (f'<w:gridSpan w:val="{span}"/>' if span > 1 else "") + (f'<w:vMerge w:val="{merge}"/>' if merge == "restart" else "<w:vMerge/>" if merge else "")
    return f'<w:tc><w:tcPr>{props}</w:tcPr>{w_paragraph(w_run(text) if text else "")}</w:tc>'


def make_docx(path):
    """Word document with headings, lists, a table, an image, a footnote and links."""
    image = (
        '<w:r><w:drawing><wp:inline xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">'
        '<wp:extent cx="3048000" cy="2286000"/><wp:docPr id="1" name="Picture 1" descr="桃花源"/>'
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:blipFill><a:blip r:embed="rIdImage"/></pic:blipFill></pic:pic>'
        '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>')
    long_text = "Word 文档会被转换为可重排的 XHTML 章节，按照一级标题切分，并保留段落样式、列表编号、表格和图片。" * 3
    body = [
        w_paragraph(w_run("Word 解析示例"), style="Title"),
        w_paragraph(w_run("第一章 概述"), style="Heading1"),
        w_paragraph(w_run("这是一段包含") + w_run("粗体", bold=True) + w_run("、") + w_run("斜体", italic=True) + w_run("和")
                    + w_run("下划线", underline=True) + w_run("的正文，还有一个脚注")
                    + '<w:r><w:rPr><w:rStyle w:val="FootnoteReference"/></w:rPr><w:footnoteReference w:id="1"/></w:r>'
                    + w_run("。访问 ") + '<w:hyperlink r:id="rIdLink">' + w_run("Readium 官网") + "</w:hyperlink>" + w_run("。")),
        '<w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:bookmarkStart w:id="0" w:name="features"/>'
        + w_run("1.1 支持的元素") + '<w:bookmarkEnd w:id="0"/></w:p>',
        w_paragraph(w_run("标题与目录"), num=("1", 0)),
        w_paragraph(w_run("列表与编号"), num=("1", 0)),
        w_paragraph(w_run("多级列表的第二级"), num=("1", 1)),
        w_paragraph(w_run("表格、图片与脚注"), num=("1", 0)),
        w_paragraph(w_run("项目符号列表"), num=("2", 0)),
        w_paragraph(w_run("居中对齐的段落"), align="center"),
        w_paragraph(w_run(long_text)),
        w_paragraph(w_run("第二章 表格与图片"), style="Heading1"),
        '<w:tbl><w:tblGrid><w:gridCol/><w:gridCol/><w:gridCol/></w:tblGrid>'
        + "<w:tr>" + w_cell("格式") + w_cell("说明", span=2) + "</w:tr>"
        + "<w:tr>" + w_cell("TXT", merge="restart") + w_cell("编码") + w_cell("UTF-8 / GBK / Big5") + "</w:tr>"
        + "<w:tr>" + w_cell("", merge="continue") + w_cell("章节") + w_cell("第 N 章 / Chapter N") + "</w:tr>"
        + "<w:tr>" + w_cell("DOCX") + w_cell("结构") + w_cell("标题、列表、表格、脚注") + "</w:tr></w:tbl>",
        w_paragraph(image, align="center"),
        w_paragraph(w_run("图 1 桃花源"), align="center"),
        w_paragraph(w_run("返回") + '<w:hyperlink w:anchor="features">' + w_run("支持的元素") + "</w:hyperlink>" + w_run("。")),
        w_paragraph(w_run("第三章 长文本"), style="Heading1"),
    ] + [w_paragraph(w_run(long_text)) for _ in range(30)]
    document = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document {W}><w:body>{"".join(body)}<w:sectPr/></w:body></w:document>'

    def style(identifier, name, kind="paragraph", extra="", default=False):
        flag = ' w:default="1"' if default else ""
        return f'<w:style w:type="{kind}" w:styleId="{identifier}"{flag}><w:name w:val="{name}"/>{extra}</w:style>'
    styles = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles {W}>'
              + style("Normal", "Normal", default=True)
              + style("Title", "Title", extra='<w:basedOn w:val="Normal"/>')
              + style("Heading1", "heading 1", extra='<w:basedOn w:val="Normal"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr>')
              + style("Heading2", "heading 2", extra='<w:basedOn w:val="Normal"/><w:pPr><w:outlineLvl w:val="1"/></w:pPr>')
              + style("FootnoteReference", "footnote reference", kind="character", extra='<w:rPr><w:vertAlign w:val="superscript"/></w:rPr>')
              + "</w:styles>")
    numbering = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:numbering {W}>'
                 '<w:abstractNum w:abstractNumId="0">'
                 '<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/><w:pPr><w:ind w:left="420" w:hanging="420"/></w:pPr></w:lvl>'
                 '<w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/><w:lvlText w:val="%1.%2)"/><w:pPr><w:ind w:left="840" w:hanging="420"/></w:pPr></w:lvl>'
                 '</w:abstractNum>'
                 '<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="\uf06c"/>'
                 '<w:pPr><w:ind w:left="420" w:hanging="420"/></w:pPr></w:lvl></w:abstractNum>'
                 '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>'
                 '</w:numbering>')
    footnotes = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:footnotes {W}>'
                 '<w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>'
                 '<w:footnote w:id="1">' + w_paragraph(w_run("脚注会以弹窗的形式显示。")) + '</w:footnote></w:footnotes>')
    core = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
            'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Word 解析示例</dc:title><dc:creator>ReadiumOC</dc:creator>'
            '<dc:language>zh-CN</dc:language></cp:coreProperties>')
    content_types = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                     '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                     '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                     '<Default Extension="xml" ContentType="application/xml"/><Default Extension="jpeg" ContentType="image/jpeg"/>'
                     '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
                     '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
                     '</Types>')
    package_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                    f'<Relationship Id="rId1" Type="{REL}/officeDocument" Target="word/document.xml"/>'
                    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
                    '</Relationships>')
    document_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                     '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                     f'<Relationship Id="rIdStyles" Type="{REL}/styles" Target="styles.xml"/>'
                     f'<Relationship Id="rIdNumbering" Type="{REL}/numbering" Target="numbering.xml"/>'
                     f'<Relationship Id="rIdFootnotes" Type="{REL}/footnotes" Target="footnotes.xml"/>'
                     f'<Relationship Id="rIdImage" Type="{REL}/image" Target="media/image1.jpeg"/>'
                     f'<Relationship Id="rIdLink" Type="{REL}/hyperlink" Target="https://readium.org" TargetMode="External"/>'
                     '</Relationships>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("[Content_Types].xml", content_types)
        archive.writestr("_rels/.rels", package_rels)
        archive.writestr("docProps/core.xml", core)
        archive.writestr("word/document.xml", document)
        archive.writestr("word/_rels/document.xml.rels", document_rels)
        archive.writestr("word/styles.xml", styles)
        archive.writestr("word/numbering.xml", numbering)
        archive.writestr("word/footnotes.xml", footnotes)
        archive.write(os.path.join(ASSETS, "taohuayuan.jpg"), "word/media/image1.jpeg")


def main():
    os.makedirs(OUTPUT, exist_ok=True)
    make_reflowable(os.path.join(OUTPUT, "classical_chinese.epub"))
    make_fixed_layout(os.path.join(OUTPUT, "fixed_layout.epub"))
    make_comic(os.path.join(OUTPUT, "comic.cbz"))
    make_text(os.path.join(OUTPUT, "chinese_novel.txt"))
    make_docx(os.path.join(OUTPUT, "word_sample.docx"))
    shutil.copy(os.path.join(ASSETS, "sample.pdf"), os.path.join(OUTPUT, "sample.pdf"))
    print("Sample books written to", OUTPUT)


if __name__ == "__main__":
    main()
