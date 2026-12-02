"""펫클 홈페이지 빌드: src/*.md·src/home.html → public/*.html

사용법:  python build.py      (필요: pip install markdown)
날짜를 바꾸려면 아래 두 줄만 수정 후 다시 실행.

- index.html = 소개 페이지(src/home.html). 판매 상품 예시는
  tool/shop_import/out/products.json, 배송비 숫자는 tool/shop_import/build_catalog.py에서
  읽는다(지어내지 않는다 — 못 찾은 숫자는 "주문서에 표시된 금액"으로).
- public/ 안의 다른 파일(app-ads.txt, img/)은 건드리지 않는다.
"""
import json
import pathlib
import re

import markdown

PRIVACY_DATE = "2026년 12월 1일"
TERMS_DATE = "2026년 11월 20일"   # ← 실제 Play 출시일(프로덕션 공개일)로 맞출 것

ROOT = pathlib.Path(__file__).parent
SRC, OUT = ROOT / "src", ROOT / "public"
REPO = ROOT.parent
PRODUCTS = REPO / "tool" / "shop_import" / "out" / "products.json"
CATALOG = REPO / "tool" / "shop_import" / "build_catalog.py"

PLAY_URL = "https://play.google.com/store/apps/details?id=com.petcheck.petcliniccheck"
FTC_URL = "https://www.ftc.go.kr/bizCommPop.do?wrkr_no=1052852433"

# 머리 메뉴 순서 = 이 순서. (slug → (메뉴 이름, 문서 제목))
PAGES = {
    "index": ("홈", "동물병원 확인 · 우리 아이 기록 · 반려동물 용품"),
    "shipping-refund": ("배송·교환·환불", "배송·교환·환불 안내"),
    "terms": ("이용약관", "이용약관"),
    "privacy": ("개인정보처리방침", "개인정보처리방침"),
    "delete-account": ("계정 삭제 요청", "계정 삭제 요청"),
}

CATEGORY_LABEL = {"treat": "간식", "apparel": "옷", "hygiene": "위생용품", "living": "생활용품", "toy": "장난감"}

FOOTER = f"""<footer><div class="wrap">
<p>상호 아깽이상점 · 대표 박수연</p>
<p>사업자등록번호 105-28-52433 (<a href="{FTC_URL}">사업자 정보 확인</a>) · 통신판매업 신고 제2026-인천검단-0037호</p>
<p>주소 인천광역시 검단구 솔모랭이길10, 301호</p>
<p>고객센터 010-4447-1891 · miyaongshop@gmail.com</p>
<p>결제대행 토스페이먼츠 주식회사</p>
<p>© 아깽이상점</p>
</div></footer>"""

TEMPLATE = """<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} · 펫클</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+KR:wght@400;600&display=swap" rel="stylesheet">
<style>
:root {{ --navy:#1B4D8C; --cream:#FFF8EC; --ink:#1f2933; --muted:#5b6672; --line:#e6dccb; }}
* {{ box-sizing:border-box; }}
body {{ margin:0; background:var(--cream); color:var(--ink);
  font:16px/1.75 "IBM Plex Sans KR", system-ui, sans-serif; }}
header {{ background:var(--navy); color:#fff; padding:14px 16px; }}
header .wrap {{ display:flex; gap:8px 16px; align-items:center; flex-wrap:wrap; }}
header b {{ font-size:18px; margin-right:auto; }}
header nav {{ display:flex; flex-wrap:wrap; gap:4px 14px; }}
header a {{ color:#dce7f5; text-decoration:none; font-size:14px; white-space:nowrap; }}
header a[aria-current] {{ color:#fff; text-decoration:underline; }}
.wrap {{ max-width:760px; margin:0 auto; }}
main {{ padding:28px 16px 64px; }}
h1 {{ color:var(--navy); font-size:26px; line-height:1.35; margin:0 0 20px; }}
h2 {{ color:var(--navy); font-size:19px; margin:36px 0 10px; padding-top:14px; border-top:1px solid var(--line); }}
h3 {{ font-size:16px; margin:22px 0 6px; }}
a {{ color:var(--navy); }}
ul, ol {{ padding-left:22px; }}
blockquote {{ margin:16px 0; padding:10px 14px; background:#fff; border-left:3px solid var(--navy); color:var(--muted); }}
blockquote p {{ margin:0; }}
.table {{ overflow-x:auto; }}
table {{ border-collapse:collapse; width:100%; background:#fff; font-size:14px; margin:10px 0; }}
th, td {{ border:1px solid var(--line); padding:8px 10px; text-align:left; vertical-align:top; }}
th {{ background:#f3ecdf; }}
.hero {{ text-align:center; padding:8px 0 4px; }}
.hero img {{ display:block; margin:0 auto 8px; }}
.hero h1 {{ font-size:32px; margin:0 0 4px; }}
.lead {{ font-size:18px; margin:0 0 18px; }}
.note {{ color:var(--muted); font-size:13px; }}
.button {{ display:inline-block; min-height:48px; padding:12px 24px; border-radius:999px; background:var(--navy);
  color:#fff; text-decoration:none; font-weight:600; }}
.button.secondary {{ background:transparent; color:var(--navy); border:1.5px solid var(--navy); padding:10px 22px; }}
.cards {{ display:grid; grid-template-columns:repeat(auto-fit, minmax(200px, 1fr)); gap:12px; }}
.card {{ background:#fff; border:1px solid var(--line); border-radius:22px; padding:4px 18px 8px; }}
.card h3 {{ color:var(--navy); margin-top:14px; }}
.price {{ font-variant-numeric:tabular-nums; white-space:nowrap; }}
footer {{ color:var(--muted); font-size:13px; line-height:1.6; padding:20px 0 32px; border-top:1px solid var(--line); }}
footer p {{ margin:2px 0; }}
footer .wrap {{ padding:0 16px; }}
</style>
</head>
<body>
<header><div class="wrap"><b>펫클</b><nav>{nav}</nav></div></header>
<main class="wrap">{body}</main>
{footer}
</body>
</html>
"""


def nav(current: str) -> str:
    return "".join(
        f'<a href="{slug}.html"{" aria-current=page" if slug == current else ""}>{label}</a>'
        for slug, (label, _) in PAGES.items()
    )


def won(n: int) -> str:
    return f"{n:,}원"


def shipping_numbers() -> dict:
    """build_catalog.py의 배송비 숫자(못 찾으면 그 키는 없음)."""
    src = CATALOG.read_text(encoding="utf-8") if CATALOG.exists() else ""
    found = {}
    for key, pattern in {
        "ship": r"^SHIP_FEE\s*=\s*(\d+)",
        "free": r"^FREE_OVER\s*=\s*(\d+)",
        "bulky": r"^BULKY_FEE\s*=\s*(\d+)",
        "jeju": r'"extraJejuFee"\s*:\s*(\d+)',
    }.items():
        m = re.search(pattern, src, re.M)
        if m:
            found[key] = int(m.group(1))
    return found


def shipping_lines(n: dict) -> list:
    lines = []
    if "ship" in n and "free" in n:
        lines.append(f"배송비는 {won(n['ship'])}이고, 일반 상품을 {won(n['free'])} 이상 사면 무료예요.")
    else:
        lines.append("배송비는 주문서에 표시된 금액이에요.")
    if "bulky" in n:
        lines.append(f"배변판·켄넬처럼 따로 배송하는 상품은 무료배송 기준과 관계없이 1종마다 {won(n['bulky'])}이 더해져요.")
    else:
        lines.append("배변판·켄넬처럼 따로 배송하는 상품은 주문서에 표시된 배송비가 1종마다 더해져요.")
    if "jeju" in n:
        lines.append(f"제주 지역은 {won(n['jeju'])}이 더해지고, 그 밖의 도서산간 추가 배송비는 주문서에 표시된 금액을 따라요.")
    else:
        lines.append("제주·도서산간 추가 배송비는 주문서에 표시된 금액을 따라요.")
    return lines


def sample_products(limit: int = 4) -> list:
    """판매 중 상품에서 카테고리가 겹치지 않게, 옵션 값 차이가 없는 일반 상품만 골라 (이름, 가격, 카테고리)."""
    if not PRODUCTS.exists():
        return []
    items = json.loads(PRODUCTS.read_text(encoding="utf-8"))
    picked, seen = [], set()
    for p in sorted(items, key=lambda x: x.get("sortOrder", 0)):
        cat = p.get("category")
        if p.get("status") != "active" or cat in seen or cat not in CATEGORY_LABEL:
            continue
        if p.get("tags") or p.get("minQty", 1) != 1 or p.get("shippingClass") != "standard":
            continue
        if any(o.get("extraPrice", 0) for o in p.get("options", [])):
            continue
        picked.append((p["name"], int(p["price"]), CATEGORY_LABEL[cat]))
        seen.add(cat)
        if len(picked) == limit:
            break
    return picked


def products_table(items: list) -> str:
    if not items:
        return ""
    rows = "".join(
        f'<tr><td>{cat}</td><td>{name}</td><td class="price">{won(price)}</td></tr>' for name, price, cat in items
    )
    return f'<div class="table"><table><thead><tr><th>분류</th><th>상품 예시</th><th>가격</th></tr></thead><tbody>{rows}</tbody></table></div>'


def render_markdown(text: str) -> str:
    body = markdown.markdown(text, extensions=["tables", "sane_lists"])
    return body.replace("<table>", '<div class="table"><table>').replace("</table>", "</table></div>")


def page_body(slug: str, ship: dict) -> str:
    if slug == "index":
        html = (SRC / "home.html").read_text(encoding="utf-8")
        summary = " ".join(shipping_lines(ship)[:2])
        html = (html.replace("{{PLAY_URL}}", PLAY_URL)
                .replace("{{SAMPLE_PRODUCTS}}", products_table(sample_products()))
                .replace("{{SHIPPING_SUMMARY}}", summary))
        assert "{{" not in html, "치환 안 된 자리표시자: index"
        return html
    text = (SRC / f"{slug}.md").read_text(encoding="utf-8")
    text = (text.replace("{{PRIVACY_DATE}}", PRIVACY_DATE).replace("{{TERMS_DATE}}", TERMS_DATE)
            .replace("{{SHIPPING_LINES}}", "\n".join(f"- {line}" for line in shipping_lines(ship))))
    assert "{{" not in text, f"치환 안 된 자리표시자: {slug}"
    return render_markdown(text)


def main() -> None:
    OUT.mkdir(exist_ok=True)
    ship = shipping_numbers()
    for slug, (_, title) in PAGES.items():
        html = TEMPLATE.format(title=title, nav=nav(slug), body=page_body(slug, ship), footer=FOOTER)
        (OUT / f"{slug}.html").write_text(html, encoding="utf-8")
        print("built", slug)


if __name__ == "__main__":
    main()
