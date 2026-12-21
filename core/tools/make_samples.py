"""테스트용 md 샘플 생성: 표, base64 이미지(작은 것/큰 것), XSS, 대용량 문서."""
import base64, os, random, struct, sys, zlib

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "samples")
os.makedirs(OUT, exist_ok=True)


def png(w, h, seed):
    rnd = random.Random(seed)
    rows = []
    for y in range(h):
        row = bytearray([0])
        for x in range(w):
            row += bytes(((x * 255 // w) ^ rnd.randrange(40), (y * 255 // h), (seed * 37) % 256))
        rows.append(bytes(row))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(rows), 1)) + chunk(b"IEND", b""))


def data_uri(b):
    return "data:image/png;base64," + base64.b64encode(b).decode()


def write(name, text):
    with open(os.path.join(OUT, name), "w", encoding="utf-8") as f:
        f.write(text)


# 1) 표
wide_head = "| " + " | ".join(f"열{i}" for i in range(1, 31)) + " |"
wide_sep = "|" + "---|" * 30
wide_rows = "\n".join("| " + " | ".join(f"{r}-{c}" for c in range(1, 31)) + " |" for r in range(1, 8))
write("01_표.md", f"""# 표 렌더링 테스트

## GFM 기본 표 (정렬)

| 항목 | 왼쪽 | 가운데 | 오른쪽 |
|:---|:---|:---:|---:|
| 사과 | 빨강 | 100 | 1,200원 |
| **바나나** | `노랑` | 2,000 | 900원 |
| 포도 | ~~보라~~ | 30 | [링크](https://example.com) |

## 열 30개짜리 넓은 표 (가로 스크롤)

{wide_head}
{wide_sep}
{wide_rows}

## 셀 안에 긴 한국어 문장

| 구분 | 설명 |
|---|---|
| 신청자격 | 공고일 기준 만 39세 이하이면서 창업 3년 이내인 기업의 대표자로서, 다른 정부 지원사업에 동시에 선정되지 않은 자 |
| 지원금액 | 최대 1억 원(평균 7천만 원) |

## raw HTML 표 (병합 셀)

<table>
<thead><tr><th rowspan="2">지역</th><th colspan="2">2025</th><th colspan="2">2026</th></tr>
<tr><th>상반기</th><th>하반기</th><th>상반기</th><th>하반기</th></tr></thead>
<tbody>
<tr><td>서울</td><td>120</td><td>135</td><td>150</td><td>160</td></tr>
<tr><td>부산</td><td colspan="2">80 (연간)</td><td>45</td><td>50</td></tr>
</tbody>
</table>

## 셀 안의 base64 이미지

| 아이콘 | 이름 |
|---|---|
| ![a]({data_uri(png(24, 24, 1))}) | 빨강 |
| ![b]({data_uri(png(24, 24, 2))}) | 파랑 |
""")

# 2) base64
small = data_uri(png(64, 64, 3))
big = png(1600, 1200, 4)  # 랜덤 노이즈라 압축이 잘 안 돼 수 MB가 됨
write("02_base64.md", f"""# base64 이미지 테스트

작은 이미지(인라인):

![small]({small})

참조식 링크:

![ref][logo]

HTML img 태그:

<img src="{small}" width="120" alt="html img">

큰 이미지 (원본 {len(big) / 1024 / 1024:.1f} MB):

![big]({data_uri(big)})

끝.

[logo]: {data_uri(png(48, 48, 5))}
""")

# 3) XSS / 보안
write("03_보안.md", """# 보안 테스트 (아무 일도 일어나지 않아야 정상)

<script>document.body.innerHTML='SCRIPT 실행됨'</script>

<img src="x" onerror="document.body.innerHTML='ONERROR 실행됨'">

<iframe src="https://example.com"></iframe>

[js 링크](javascript:alert(1))

![외부 이미지 차단](https://example.com/tracker.png)

<div onclick="alert(1)">클릭해도 반응 없어야 함</div>

<style>body{background:red!important}</style>

정상 텍스트가 보이면 통과.
""")

# 4) 대용량 + 일반 문법
parts = ["# 대용량 문서\n\n[[각주 테스트]][^1]\n\n- [x] 완료한 일\n- [ ] 남은 일\n\n```python\nprint('hello')\n```\n\n> 인용문\n\n[^1]: 각주 내용\n"]
for i in range(1, 801):
    parts.append(f"\n## 섹션 {i}\n\n본문 {i}: 정책줍줍은 공고를 조건에 맞춰 알려주는 서비스입니다. **굵게**, *기울임*, `코드`, https://example.com 자동 링크.\n\n| 번호 | 값 | 비고 |\n|---|---|---|\n| {i} | {i * 3} | 행 |\n| {i + 1} | {i * 7} | 행 |\n")
write("04_대용량.md", "".join(parts))
print("samples ->", os.path.abspath(OUT))
